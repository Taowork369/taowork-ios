// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only
// Marco Movie iOS — Regression Tests for Floating Search Grab-Handle Math,
// Fixed & One-Time Search Source Groups, and Standalone Online Subtitle Search & API Credentials

import CoreFoundation
import Foundation
import XCTest
@testable import MarcoIOSCore

final class SearchSourceGroupsAndOnlineSubtitleTests: XCTestCase {
    private func makeTempDirectory(prefix: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeSite(key: String, name: String) -> CmsSite {
        CmsSite(key: key, name: name, type: 3, api: "csp_Test", ext: "{}")
    }

    // MARK: - Search Source Groups & One-Time Single / Multi Scope

    func testFixedSourceGroupCrudAndTargetSiteResolution() {
        let sites = [
            makeSite(key: "wogg", name: "玩偶"),
            makeSite(key: "muxia", name: "木偶"),
            makeSite(key: "guazi", name: "瓜子"),
            makeSite(key: "duoduo", name: "多多"),
        ]

        let g1 = SearchSourceGroup(id: "grp_4k", name: "  4K 网盘\n ", siteKeys: ["wogg", "muxia", "wogg", "  "])
        XCTAssertEqual(g1.name, "4K 网盘")
        XCTAssertEqual(g1.siteKeys, ["wogg", "muxia"])

        let groups = SearchSourceScopeResolver.upsertGroup(g1, in: [])
        XCTAssertEqual(groups.count, 1)

        // Fixed group resolves exact subset in eligibleSites order
        let fixedResolved = SearchSourceScopeResolver.resolveTargetSites(
            mode: .fixedGroup(groupId: "grp_4k"),
            groups: groups,
            eligibleSites: sites
        )
        XCTAssertEqual(fixedResolved.map(\.key), ["wogg", "muxia"])
        let fixedSummary = SearchSourceScopeResolver.scopeSummary(
            mode: .fixedGroup(groupId: "grp_4k"),
            groups: groups,
            eligibleSites: sites
        )
        XCTAssertEqual(fixedSummary.badgeTitle, "4K 网盘 (2)")
        XCTAssertTrue(fixedSummary.isFiltered)

        // One-time single-select source
        let singleResolved = SearchSourceScopeResolver.resolveTargetSites(
            mode: .adHoc(siteKeys: ["guazi"]),
            groups: groups,
            eligibleSites: sites
        )
        XCTAssertEqual(singleResolved.map(\.key), ["guazi"])
        let singleSummary = SearchSourceScopeResolver.scopeSummary(
            mode: .adHoc(siteKeys: ["guazi"]),
            groups: groups,
            eligibleSites: sites
        )
        XCTAssertEqual(singleSummary.badgeTitle, "单选 · 瓜子")
        XCTAssertEqual(singleSummary.matchedCount, 1)
        XCTAssertTrue(singleSummary.isFiltered)

        // One-time multi-select sources
        let multiResolved = SearchSourceScopeResolver.resolveTargetSites(
            mode: .adHoc(siteKeys: ["wogg", "duoduo"]),
            groups: groups,
            eligibleSites: sites
        )
        XCTAssertEqual(multiResolved.map(\.key), ["wogg", "duoduo"])
        let multiSummary = SearchSourceScopeResolver.scopeSummary(
            mode: .adHoc(siteKeys: ["wogg", "duoduo"]),
            groups: groups,
            eligibleSites: sites
        )
        XCTAssertEqual(multiSummary.badgeTitle, "单次多选 (2)")
        XCTAssertEqual(multiSummary.matchedCount, 2)

        // Stale / unmatched group safely falls back to all eligible sites
        let staleResolved = SearchSourceScopeResolver.resolveTargetSites(
            mode: .adHoc(siteKeys: ["removed_site"]),
            groups: groups,
            eligibleSites: sites
        )
        XCTAssertEqual(staleResolved.count, sites.count)

        // Deleting active group resets activeGroupId to nil
        let initialState = SearchSourceGroupState(groups: groups, activeGroupId: "grp_4k")
        let afterDelete = SearchSourceScopeResolver.deleteGroup(id: "grp_4k", from: initialState)
        XCTAssertTrue(afterDelete.groups.isEmpty)
        XCTAssertNil(afterDelete.activeGroupId)
    }

    func testFloatingSearchGrabHandleDragDecisions() {
        // Pull upward beyond threshold promotes to full SearchViewController
        XCTAssertEqual(
            SearchSourceScopeResolver.floatingSearchDragDecision(translationY: -80, velocityY: -120),
            .expandToFullSearch
        )
        // Quick upward flick promotes even with modest displacement
        XCTAssertEqual(
            SearchSourceScopeResolver.floatingSearchDragDecision(translationY: -22, velocityY: -620),
            .expandToFullSearch
        )
        // Downward pull or flick dismisses overlay
        XCTAssertEqual(
            SearchSourceScopeResolver.floatingSearchDragDecision(translationY: 72, velocityY: 90),
            .dismiss
        )
        XCTAssertEqual(
            SearchSourceScopeResolver.floatingSearchDragDecision(translationY: 20, velocityY: 540),
            .dismiss
        )
        // Small accidental jitter settles cleanly back to floating bar
        XCTAssertEqual(
            SearchSourceScopeResolver.floatingSearchDragDecision(translationY: -12, velocityY: -100),
            .settle
        )
        XCTAssertEqual(
            SearchSourceScopeResolver.floatingSearchDragDecision(translationY: 10, velocityY: 80),
            .settle
        )
    }

    // MARK: - Storage Persistence & Privacy Space Isolation

    func testSearchSourceGroupsAndSubtitleCredentialsPersistAndIsolatePrivacySpace() throws {
        let dir = try makeTempDirectory(prefix: "marco_search_sub_store")
        defer { try? FileManager.default.removeItem(at: dir) }

        let keychain = InMemoryKeychainStore()
        let storage = IOSStorageManager(storageDirectory: dir, keychain: keychain)

        // 1. Search source groups isolated between public and private spaces
        let pubGroup = SearchSourceGroup(id: "pub_1", name: "常用源", siteKeys: ["wogg", "guazi"])
        let privGroup = SearchSourceGroup(id: "priv_1", name: "私密源", siteKeys: ["secret_site"])
        storage.upsertSearchSourceGroup(pubGroup, isPrivateSpace: false)
        storage.setActiveSearchSourceGroupId("pub_1", isPrivateSpace: false)
        storage.upsertSearchSourceGroup(privGroup, isPrivateSpace: true)
        storage.setActiveSearchSourceGroupId("priv_1", isPrivateSpace: true)

        XCTAssertEqual(storage.searchSourceGroups(isPrivateSpace: false).map(\.id), ["pub_1"])
        XCTAssertEqual(storage.activeSearchSourceGroupId(isPrivateSpace: false), "pub_1")
        XCTAssertEqual(storage.searchSourceGroups(isPrivateSpace: true).map(\.id), ["priv_1"])
        XCTAssertEqual(storage.activeSearchSourceGroupId(isPrivateSpace: true), "priv_1")

        // 2. Online subtitle API credentials persisted in Keychain and isolated across spaces
        storage.saveAssrtApiToken("assrt_pub_token_123", isPrivateSpace: false)
        storage.saveOpenSubtitlesApiKey("os_pub_key_456", isPrivateSpace: false)
        storage.saveCustomSubtitleApiUrl("https://subtitle.example/search", isPrivateSpace: false)
        storage.saveCustomSubtitleApiKey("custom_pub_secret", isPrivateSpace: false)

        storage.saveAssrtApiToken("assrt_priv_token_999", isPrivateSpace: true)
        XCTAssertEqual(storage.assrtApiToken(isPrivateSpace: false), "assrt_pub_token_123")
        XCTAssertEqual(storage.assrtApiToken(isPrivateSpace: true), "assrt_priv_token_999")
        XCTAssertEqual(storage.openSubtitlesApiKey(isPrivateSpace: true), "")

        // Reload fresh instance from disk + same Keychain
        let reloaded = IOSStorageManager(storageDirectory: dir, keychain: keychain)
        XCTAssertEqual(reloaded.searchSourceGroups(isPrivateSpace: false).map(\.name), ["常用源"])
        XCTAssertEqual(reloaded.activeSearchSourceGroupId(isPrivateSpace: false), "pub_1")
        XCTAssertEqual(reloaded.searchSourceGroups(isPrivateSpace: true).map(\.name), ["私密源"])
        XCTAssertEqual(reloaded.assrtApiToken(isPrivateSpace: false), "assrt_pub_token_123")
        XCTAssertEqual(reloaded.openSubtitlesApiKey(isPrivateSpace: false), "os_pub_key_456")
        XCTAssertEqual(reloaded.customSubtitleApiUrl(isPrivateSpace: false), "https://subtitle.example/search")
        XCTAssertEqual(reloaded.customSubtitleApiKey(isPrivateSpace: false), "custom_pub_secret")
        XCTAssertTrue(reloaded.hasAnyOnlineSubtitleApiConfigured)

        // Clearing credentials empties Keychain entries cleanly
        reloaded.saveAssrtApiToken("", isPrivateSpace: false)
        reloaded.saveOpenSubtitlesApiKey("", isPrivateSpace: false)
        reloaded.saveCustomSubtitleApiUrl("", isPrivateSpace: false)
        XCTAssertFalse(reloaded.hasAnyOnlineSubtitleApiConfigured)
    }

    // MARK: - Online Subtitle Search Service

    func testOnlineSubtitleMissingCredentialsAndPrivacyFuse() async throws {
        let service = OnlineSubtitleSearchService(httpFetcher: { _ in
            XCTFail("Must not issue HTTP requests when credentials are missing or in Privacy Space")
            throw MarcoError.networkFailure("unexpected")
        })

        // Empty credentials report missingCredentials without throwing
        let emptyResp = try await service.searchSubtitles(
            query: "Inception",
            credentials: OnlineSubtitleCredentials(),
            isPrivateSpace: false
        )
        XCTAssertTrue(emptyResp.missingCredentials)
        XCTAssertTrue(emptyResp.candidates.isEmpty)

        // Privacy Space fuse blocks external network search & download
        let creds = OnlineSubtitleCredentials(assrtToken: "tok_abc")
        do {
            _ = try await service.searchSubtitles(query: "Inception", credentials: creds, isPrivateSpace: true)
            XCTFail("Expected privacy space fuse to throw")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("隐私空间"))
        }

        let statuses = await service.testConnectivity(credentials: creds, isPrivateSpace: true)
        XCTAssertTrue(statuses.allSatisfy { !$0.isReachable && $0.message.contains("隐私空间") })
    }

    private final class LockedRequestCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var urls: [String] = []
        private var downloadPosts: Int = 0

        func record(method: String, url: String) {
            lock.lock()
            urls.append("\(method) \(url)")
            if url.contains("/api/v1/download") {
                downloadPosts += 1
            }
            lock.unlock()
        }

        var downloadPostCount: Int {
            lock.lock()
            defer { lock.unlock() }
            return downloadPosts
        }
    }

    func testOpenSubtitlesLazyDownloadDoesNotBurnQuotaDuringSearch() async throws {
        let outDir = try makeTempDirectory(prefix: "marco_os_sub")
        defer { try? FileManager.default.removeItem(at: outDir) }

        let counter = LockedRequestCounter()

        let srtText = """
        1
        00:00:01,000 --> 00:00:03,500
        你好，盗梦空间

        2
        00:00:04,000 --> 00:00:06,200
        Welcome to Marco Movie
        """

        let service = OnlineSubtitleSearchService(
            httpFetcher: { request in
                let urlStr = request.url?.absoluteString ?? ""
                counter.record(method: request.httpMethod ?? "GET", url: urlStr)

                let url = request.url!
                if urlStr.contains("api.opensubtitles.com/api/v1/subtitles") {
                    XCTAssertEqual(request.value(forHTTPHeaderField: "Api-Key"), "os_test_key_777")
                    let payload = """
                    {
                      "data": [
                        {
                          "id": "sub_101",
                          "attributes": {
                            "release": "Inception.2010.BluRay.CHS",
                            "language": "zh-cn",
                            "format": "srt",
                            "download_count": 4200,
                            "ratings": 9.2,
                            "files": [{ "file_id": 98765, "file_name": "Inception.zh-cn.srt" }]
                          }
                        }
                      ]
                    }
                    """
                    let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
                    return (Data(payload.utf8), resp)
                }

                if urlStr.contains("api.opensubtitles.com/api/v1/download") {
                    XCTAssertEqual(request.httpMethod, "POST")
                    let payload = """
                    {
                      "link": "https://cdn.example/files/inception_zh.srt",
                      "file_name": "Inception.zh-cn.srt"
                    }
                    """
                    let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
                    return (Data(payload.utf8), resp)
                }

                if urlStr == "https://cdn.example/files/inception_zh.srt" {
                    let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
                    return (Data(srtText.utf8), resp)
                }

                throw MarcoError.networkFailure("Unexpected URL \(urlStr)")
            },
            outputDirectory: outDir
        )

        let creds = OnlineSubtitleCredentials(openSubtitlesApiKey: "os_test_key_777")

        // Stage 1: Search MUST NOT call /api/v1/download
        let searchResp = try await service.searchSubtitles(
            query: "Inception",
            year: "2010",
            credentials: creds
        )
        XCTAssertFalse(searchResp.missingCredentials)
        XCTAssertEqual(searchResp.candidates.count, 1)
        XCTAssertEqual(counter.downloadPostCount, 0, "Searching OpenSubtitles must never burn daily download quota")
        let candidate = try XCTUnwrap(searchResp.candidates.first)
        XCTAssertEqual(candidate.openSubtitlesFileId, 98765)
        XCTAssertEqual(candidate.downloadUrl, "")

        // Stage 2: Downloading selected candidate lazily resolves /api/v1/download and writes UTF-8 file
        let dlResult = try await service.downloadAndMaterialize(
            candidate: candidate,
            credentials: creds
        )
        XCTAssertEqual(counter.downloadPostCount, 1)
        XCTAssertEqual(dlResult.cues.count, 2)
        XCTAssertEqual(dlResult.detectedEncoding, "UTF-8")
        XCTAssertTrue(FileManager.default.fileExists(atPath: dlResult.localUtf8FileUrl.path))
        XCTAssertTrue(dlResult.track.title.contains("OpenSubtitles"))
    }

    func testAssrtLazyDetailZipGb18030UnpackAndCustomApiSupport() async throws {
        let outDir = try makeTempDirectory(prefix: "marco_assrt_custom_sub")
        defer { try? FileManager.default.removeItem(at: outDir) }

        let gbEncoding = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
            )
        )
        let ep2GbSrt = """
        1
        00:00:02,000 --> 00:00:05,000
        第二集简中测试字幕
        """
        let ep1EnSrt = """
        1
        00:00:01,000 --> 00:00:03,000
        Episode 1 English subtitle
        """
        let gbData = try XCTUnwrap(ep2GbSrt.data(using: gbEncoding))
        let zipPayload = MarcoZipArchiveReader.makeDeflatedZip(entries: [
            "Show.S01E01.eng.srt": Data(ep1EnSrt.utf8),
            "Show.S01E02.chs.srt": gbData,
        ])

        let service = OnlineSubtitleSearchService(
            httpFetcher: { request in
                let url = request.url!
                let urlStr = url.absoluteString

                if urlStr.contains("api.assrt.net/v1/sub/search") {
                    let json = """
                    {
                      "status": 0,
                      "sub": {
                        "subs": [
                          {
                            "id": 5566,
                            "native_name": "测试剧集.S01E02.简中双语",
                            "subtype": "zip",
                            "lang": { "desc": "简英双语" },
                            "vote_score": 8.8
                          }
                        ]
                      }
                    }
                    """
                    let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
                    return (Data(json.utf8), resp)
                }

                if urlStr.contains("api.assrt.net/v1/sub/detail") {
                    let json = """
                    {
                      "status": 0,
                      "sub": {
                        "subs": [
                          {
                            "id": 5566,
                            "filename": "show_bundle.zip",
                            "url": "https://cdn.example/subs/show_bundle.zip"
                          }
                        ]
                      }
                    }
                    """
                    let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
                    return (Data(json.utf8), resp)
                }

                if urlStr == "https://cdn.example/subs/show_bundle.zip" {
                    let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
                    return (zipPayload, resp)
                }

                if urlStr.hasPrefix("https://subtitle.example/search") {
                    XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer custom_key_abc")
                    XCTAssertEqual(request.value(forHTTPHeaderField: "X-API-Key"), "custom_key_abc")
                    let json = """
                    {
                      "results": [
                        {
                          "id": "c1",
                          "title": "自建站字幕 S01E02.vtt",
                          "lang": "zh-CN",
                          "format": "vtt",
                          "url": "/download/c1.vtt"
                        }
                      ]
                    }
                    """
                    let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
                    return (Data(json.utf8), resp)
                }

                throw MarcoError.networkFailure("Unexpected URL \(urlStr)")
            },
            outputDirectory: outDir
        )

        let creds = OnlineSubtitleCredentials(
            assrtToken: "assrt_tok_xyz",
            customApiUrl: "https://subtitle.example/search",
            customApiKey: "custom_key_abc"
        )

        let resp = try await service.searchSubtitles(
            query: "测试剧集",
            episodeIndex: 2,
            credentials: creds
        )
        XCTAssertEqual(resp.candidates.count, 2)
        let assrtCand = try XCTUnwrap(resp.candidates.first(where: { $0.provider == .assrt }))
        let customCand = try XCTUnwrap(resp.candidates.first(where: { $0.provider == .custom }))
        XCTAssertEqual(customCand.downloadUrl, "https://subtitle.example/download/c1.vtt")

        // Download ASSRT candidate -> resolves detail -> unpacks ZIP -> selects E02 GB18030 -> transcodes UTF-8
        let result = try await service.downloadAndMaterialize(
            candidate: assrtCand,
            credentials: creds,
            episodeIndex: 2
        )
        XCTAssertTrue(result.wasArchiveUnpacked)
        XCTAssertEqual(result.detectedEncoding, "GB18030")
        XCTAssertEqual(result.cues.count, 1)
        XCTAssertTrue(result.rawUtf8Text.contains("第二集简中测试字幕"))
    }

    func testSsrfDownloadUrlValidation() {
        let mappedLoopback = "http://" + "[::ffff:127.0.0.1]/a.srt"
        let decimalLoopback = "http://" + "2130706433/a.srt"
        let expandedV6Loopback = "http://" + "[0:0:0:0:0:0:0:1]/a.srt"

        // Third-party providers reject loopback, RFC 1918, IPv4-mapped IPv6, decimal IPv4, and non-HTTP schemes
        XCTAssertThrowsError(try OnlineSubtitleSearchService.validateDownloadUrl("http://127.0.0.1/a.srt", allowPrivateNetwork: false))
        XCTAssertThrowsError(try OnlineSubtitleSearchService.validateDownloadUrl("http://localhost:8080/a.srt", allowPrivateNetwork: false))
        XCTAssertThrowsError(try OnlineSubtitleSearchService.validateDownloadUrl("http://10.0.2.2/a.srt", allowPrivateNetwork: false))
        XCTAssertThrowsError(try OnlineSubtitleSearchService.validateDownloadUrl(mappedLoopback, allowPrivateNetwork: false))
        XCTAssertThrowsError(try OnlineSubtitleSearchService.validateDownloadUrl(decimalLoopback, allowPrivateNetwork: false))
        XCTAssertThrowsError(try OnlineSubtitleSearchService.validateDownloadUrl(expandedV6Loopback, allowPrivateNetwork: false))
        XCTAssertThrowsError(try OnlineSubtitleSearchService.validateDownloadUrl("file:///etc/passwd", allowPrivateNetwork: true))

        // Public HTTPS (including hostnames starting with "fc"/"fd") passes for third-party providers
        XCTAssertNoThrow(try OnlineSubtitleSearchService.validateDownloadUrl("https://cdn.example/sub.srt", allowPrivateNetwork: false))
        XCTAssertNoThrow(try OnlineSubtitleSearchService.validateDownloadUrl("https://fcdn.example/sub.srt", allowPrivateNetwork: false))
        XCTAssertNoThrow(try OnlineSubtitleSearchService.validateDownloadUrl("https://fd-media.example/sub.srt", allowPrivateNetwork: false))
        // LAN self-hosted API is allowed only when allowPrivateNetwork == true (custom provider)
        XCTAssertNoThrow(try OnlineSubtitleSearchService.validateDownloadUrl("http://10.0.2.2:8080/search", allowPrivateNetwork: true))
    }

    func testConnectivityDiagnosticsRedactSecrets() async {
        let secretToken = "super_secret_token_999"
        let service = OnlineSubtitleSearchService(httpFetcher: { request in
            let resp = HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!
            return (Data("{\"status\":1,\"errmsg\":\"invalid \(secretToken)\"}".utf8), resp)
        })

        let statuses = await service.testConnectivity(
            credentials: OnlineSubtitleCredentials(assrtToken: secretToken)
        )
        let assrtStatus = statuses.first(where: { $0.provider == .assrt })
        XCTAssertEqual(assrtStatus?.isConfigured, true)
        XCTAssertEqual(assrtStatus?.isReachable, false)
        XCTAssertFalse((assrtStatus?.message ?? "").contains(secretToken))
    }
}
