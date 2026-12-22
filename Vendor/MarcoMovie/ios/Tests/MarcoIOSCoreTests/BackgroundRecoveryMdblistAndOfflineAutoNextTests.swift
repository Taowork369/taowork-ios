// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only
// Marco Movie iOS — Regression tests for:
// 1. Post-background loopback TCP listener & proxy recovery (LocalHeaderProxyServer / NetdiskRangeProxyServer / Prewarmer)
// 2. MDBList API v2 Rotten Tomatoes verification, URL construction, and nested search schema
// 3. Offline cached local video multi-episode playlist assembly & local-file fast-path resolution for auto-next

import Foundation
import XCTest
@testable import MarcoIOSCore

private final class IsolatedMdblistMockURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private static var handler: (@Sendable (URLRequest) -> (status: Int, body: Data))?
    private static var capturedUrls: [String] = []

    static func install(_ newHandler: @escaping @Sendable (URLRequest) -> (status: Int, body: Data)) -> URLSession {
        lock.lock()
        handler = newHandler
        capturedUrls = []
        lock.unlock()
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [IsolatedMdblistMockURLProtocol.self]
        return URLSession(configuration: cfg)
    }

    static func recordedUrls() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return capturedUrls
    }

    static func clear() {
        lock.lock()
        handler = nil
        capturedUrls = []
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let activeHandler: (@Sendable (URLRequest) -> (status: Int, body: Data))?
        Self.lock.lock()
        if let u = request.url?.absoluteString {
            Self.capturedUrls.append(u)
        }
        activeHandler = Self.handler
        Self.lock.unlock()

        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let result: (status: Int, body: Data) = activeHandler?(request) ?? (status: 404, body: Data())
        let response = HTTPURLResponse(
            url: url,
            statusCode: result.status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json; charset=utf-8"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: result.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

final class BackgroundRecoveryMdblistAndOfflineAutoNextTests: XCTestCase {
    override func tearDown() {
        IsolatedMdblistMockURLProtocol.clear()
        StylizedTitleLogoService.clearMdblistCache()
        super.tearDown()
    }

    // MARK: - Bug 1: Post-Background Loopback Listener & Proxy Recovery

    func testLoopbackTcpListenerHealthReachabilityAndInvalidationCallback() async throws {
        let queue = DispatchQueue(label: "test.loopback.liveness")
        for mode in [LoopbackTcpListener.TransportMode.posixBsdOnly, .nwListenerOnly] {
            let listener = try await LoopbackTcpListener.start(
                queue: queue,
                loopbackOnly: true,
                transportMode: mode
            ) { conn in
                conn.cancel()
            }
            XCTAssertTrue(listener.isAlive, "Fresh \(mode) listener must be alive")
            XCTAssertTrue(listener.isListeningHealthy(), "Fresh \(mode) listener must pass OS health check")
            XCTAssertTrue(listener.verifyLoopbackReachable(), "Fresh \(mode) listener must accept loopback probe")

            let invalidatedExp = expectation(description: "invalidation-\(mode)")
            let firedOnce = MarcoOnceFlag()
            listener.setInvalidationHandler {
                if firedOnce.tryClaim() {
                    invalidatedExp.fulfill()
                }
            }

            listener.cancel()
            await fulfillment(of: [invalidatedExp], timeout: 2.0)

            XCTAssertFalse(listener.isAlive)
            XCTAssertFalse(listener.isListeningHealthy())
            XCTAssertFalse(listener.verifyLoopbackReachable())
        }
    }

    func testHeaderProxyAutoRebindsAfterSimulatedBackgroundDeathAndDiscardsStalePrewarmerLease() async throws {
        let proxy = LocalHeaderProxyServer(upstreamFetcher: { _, _, _ in
            ProxyUpstreamResponse(
                statusCode: 200,
                headers: ["Content-Type": "video/mp4"],
                body: Data("ok".utf8)
            )
        })
        defer { proxy.stop() }

        let initialReg = try await proxy.registerStreamWithId(
            url: URL(string: "https://cdn.example/movie.mp4")!,
            headers: ["Referer": "https://cdn.example/"]
        )
        let originalPort = proxy.port
        let originalGen = proxy.currentListenerGeneration
        XCTAssertGreaterThan(originalPort, 0)
        XCTAssertTrue(proxy.isListenerHealthy)
        XCTAssertTrue(proxy.hasActiveSession(initialReg.sessionId))

        // Simulate XNU killing the listening socket during background suspension.
        proxy.simulateListenerDeathForTesting()

        XCTAssertFalse(proxy.isListenerHealthy, "Dead listener must immediately report unhealthy")
        XCTAssertFalse(proxy.hasActiveSession(initialReg.sessionId), "Sessions behind dead listener must not be considered alive")

        // Foreground recovery must detect the dead listener and rebind cleanly.
        let didRebind = await proxy.recoverAfterForegroundResume()
        XCTAssertTrue(didRebind)
        XCTAssertTrue(proxy.isListenerHealthy)
        XCTAssertGreaterThan(proxy.port, 0)
        XCTAssertGreaterThan(proxy.currentListenerGeneration, originalGen)

        // Subsequent registrations (e.g., refresh / source switch) must bind and serve on the healthy port.
        let freshReg = try await proxy.registerStreamWithId(
            url: URL(string: "https://cdn.example/movie2.mp4")!,
            headers: [:]
        )
        XCTAssertTrue(proxy.hasActiveSession(freshReg.sessionId))
        XCTAssertEqual(freshReg.proxyUrl.port, Int(proxy.port))
    }

    func testRangeProxyAutoRebindsAfterSimulatedBackgroundDeath() async throws {
        let proxy = NetdiskRangeProxyServer()
        defer { proxy.stop() }

        let targetUrl = URL(string: "https://pan.example/video.mp4")!
        let policy = NetdiskHeaderPolicy(
            originUrl: targetUrl,
            baseHeaders: ["User-Agent": "TestAgent/1.0"],
            cookieDomains: []
        )
        let initialReg = try await proxy.registerStream(url: targetUrl, policy: policy)
        let initialGen = proxy.currentListenerGeneration
        XCTAssertTrue(proxy.isListenerHealthy)
        XCTAssertTrue(proxy.hasActiveResource(initialReg.resourceId))

        proxy.simulateListenerDeathForTesting()

        XCTAssertFalse(proxy.isListenerHealthy)
        XCTAssertFalse(proxy.hasActiveResource(initialReg.resourceId))

        let didRebind = await proxy.recoverAfterForegroundResume()
        XCTAssertTrue(didRebind)
        XCTAssertTrue(proxy.isListenerHealthy)
        XCTAssertGreaterThan(proxy.port, 0)
        XCTAssertGreaterThan(proxy.currentListenerGeneration, initialGen)
    }

    // MARK: - Bug 2: MDBList Official API v2 Rotten Tomatoes Verification & Lookup

    func testMdblistApiV2UrlBuildersKeyNormalizationAndNestedSearchParsing() throws {
        XCTAssertEqual(StylizedTitleLogoService.normalizeMdblistApiKey("  apikey=abc_123  "), "abc_123")
        XCTAssertEqual(StylizedTitleLogoService.normalizeMdblistApiKey("Bearer tok_999"), "tok_999")
        XCTAssertEqual(StylizedTitleLogoService.normalizeMdblistApiKey("\"quoted_key\""), "quoted_key")

        let tmdbMovieUrl = try XCTUnwrap(
            StylizedTitleLogoService.buildMdblistMediaInfoUrl(
                provider: "tmdb",
                mediaType: "movie",
                mediaId: "278",
                apiKey: "apikey=key123"
            )
        )
        XCTAssertEqual(tmdbMovieUrl.absoluteString, "https://api.mdblist.com/tmdb/movie/278?apikey=key123")

        let tmdbShowUrl = try XCTUnwrap(
            StylizedTitleLogoService.buildMdblistMediaInfoUrl(
                provider: "tmdb",
                mediaType: "tv",
                mediaId: "1396",
                apiKey: "key123"
            )
        )
        XCTAssertEqual(tmdbShowUrl.absoluteString, "https://api.mdblist.com/tmdb/show/1396?apikey=key123")

        let imdbMovieUrl = try XCTUnwrap(
            StylizedTitleLogoService.buildMdblistMediaInfoUrl(
                provider: "imdb",
                mediaType: "movie",
                mediaId: "tt0111161",
                apiKey: "key123"
            )
        )
        XCTAssertEqual(imdbMovieUrl.absoluteString, "https://api.mdblist.com/imdb/movie/tt0111161?apikey=key123")

        let searchUrl = try XCTUnwrap(
            StylizedTitleLogoService.buildMdblistSearchUrl(
                mediaType: "movie",
                query: "Dune",
                year: "2024",
                apiKey: "key123"
            )
        )
        XCTAssertEqual(searchUrl.path, "/search/movie")
        let searchComps = try XCTUnwrap(URLComponents(url: searchUrl, resolvingAgainstBaseURL: false))
        let queryMap = Dictionary(uniqueKeysWithValues: (searchComps.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(queryMap["apikey"], "key123")
        XCTAssertEqual(queryMap["query"], "Dune")
        XCTAssertEqual(queryMap["year"], "2024")

        let userUrl = try XCTUnwrap(StylizedTitleLogoService.buildMdblistUserUrl(apiKey: "key123"))
        XCTAssertEqual(userUrl.absoluteString, "https://api.mdblist.com/user?apikey=key123")

        // Verify MDBList API v2 nested `ids.imdbid` & `ids.tmdbid` search schema + year preference.
        let v2SearchJson = """
        {
          "search": [
            {
              "id": "tt0087182",
              "title": "Dune",
              "year": 1984,
              "type": "movie",
              "ids": { "imdbid": "tt0087182", "tmdbid": 841 }
            },
            {
              "id": "tt15239678",
              "title": "Dune: Part Two",
              "year": 2024,
              "type": "movie",
              "ids": { "imdbid": "tt15239678", "tmdbid": 693134 }
            }
          ]
        }
        """
        let picked = try XCTUnwrap(
            StylizedTitleLogoService.pickMdblistSearchTarget(
                from: Data(v2SearchJson.utf8),
                targetYear: "2024",
                defaultMediaType: "movie"
            )
        )
        XCTAssertEqual(picked.provider, "imdb")
        XCTAssertEqual(picked.mediaType, "movie")
        XCTAssertEqual(picked.mediaId, "tt15239678")
    }

    func testMdblistApiV2ConnectivityCheckAndRatingsFetchEndToEnd() async throws {
        let mediaPayload = """
        {
          "title": "The Shawshank Redemption",
          "year": 1994,
          "type": "movie",
          "ids": { "imdb": "tt0111161", "tmdb": 278 },
          "ratings": [
            { "source": "imdb", "value": 9.3, "score": 93 },
            { "source": "tmdb", "value": 87, "score": 87 },
            { "source": "tomatoes", "value": 89, "score": 89 },
            { "source": "tomatoesaudience", "value": 98, "score": 98 }
          ]
        }
        """

        // 1. Valid API key hits `/imdb/movie/tt0111161?apikey=...` (NOT root `/`) and verifies Tomatometer.
        let okSession = IsolatedMdblistMockURLProtocol.install { req in
            let path = req.url?.path ?? ""
            if path == "/imdb/movie/tt0111161" {
                return (200, Data(mediaPayload.utf8))
            }
            return (404, Data(#"{"error":"Not found"}"#.utf8))
        }
        let okResult = await StylizedTitleLogoService.testMdblistConnectivity(
            apiKey: "apikey=valid_free_key",
            session: okSession
        )
        XCTAssertTrue(okResult.ok, "Expected MDBList API v2 connectivity check to pass: \(okResult.message)")
        XCTAssertTrue(okResult.message.contains("89%"))
        XCTAssertEqual(
            IsolatedMdblistMockURLProtocol.recordedUrls(),
            ["https://api.mdblist.com/imdb/movie/tt0111161?apikey=valid_free_key"]
        )

        // 2. Fallback to `/user` when sample item lacks ratings still verifies valid key & reports quota.
        let userFallbackSession = IsolatedMdblistMockURLProtocol.install { req in
            let path = req.url?.path ?? ""
            if path == "/imdb/movie/tt0111161" {
                return (200, Data(#"{"title":"The Shawshank Redemption","ratings":[]}"#.utf8))
            }
            if path == "/user" {
                return (200, Data(#"{"api_requests":1000,"api_requests_count":20,"username":"tester"}"#.utf8))
            }
            return (404, Data())
        }
        let fallbackResult = await StylizedTitleLogoService.testMdblistConnectivity(
            apiKey: "valid_free_key",
            session: userFallbackSession
        )
        XCTAssertTrue(fallbackResult.ok)
        XCTAssertTrue(fallbackResult.message.contains("980/1000"))

        // 3. Invalid API key (HTTP 401) returns clear auth failure.
        let unauthSession = IsolatedMdblistMockURLProtocol.install { _ in
            (401, Data(#"{"error":"Invalid API key!"}"#.utf8))
        }
        let unauthResult = await StylizedTitleLogoService.testMdblistConnectivity(
            apiKey: "bad_key",
            session: unauthSession
        )
        XCTAssertFalse(unauthResult.ok)
        XCTAssertTrue(unauthResult.message.contains("401"))

        // 4. `fetchMdblistRatings` uses `/search/movie` -> `/imdb/movie/{id}` when `tmdbId` is nil.
        let searchFetchSession = IsolatedMdblistMockURLProtocol.install { req in
            let path = req.url?.path ?? ""
            if path == "/search/movie" {
                let searchJson = #"{"search":[{"title":"The Shawshank Redemption","year":1994,"type":"movie","ids":{"imdbid":"tt0111161","tmdbid":278}}]}"#
                return (200, Data(searchJson.utf8))
            }
            if path == "/imdb/movie/tt0111161" {
                return (200, Data(mediaPayload.utf8))
            }
            return (404, Data())
        }
        let fetchedOptional = await StylizedTitleLogoService.fetchMdblistRatings(
            tmdbId: nil,
            mediaType: "movie",
            title: "肖申克的救赎",
            originalTitle: "The Shawshank Redemption",
            year: "1994",
            apiKey: "valid_free_key",
            session: searchFetchSession
        )
        let fetched = try XCTUnwrap(fetchedOptional)
        XCTAssertEqual(fetched.rtScore, 89)
        XCTAssertEqual(fetched.rtAudienceScore, 98)
        XCTAssertEqual(fetched.imdbScore, 9.3)
        XCTAssertEqual(fetched.tmdbScore, 8.7)
    }

    // MARK: - Bug 3: Cached Local Video Multi-Episode Playlist & Offline Fast-Path

    func testOfflineDownloadPlaylistBuilderGroupsSortsAndIndexesSeriesForAutoNext() {
        func makeTask(
            id: String,
            videoId: String = "vid_100",
            title: String = "三体",
            lineName: String = "蓝光主线",
            episodeName: String,
            episodeIndex: Int,
            status: DownloadTaskStatus = .completed,
            filePath: String
        ) -> DownloadTask {
            DownloadTask(
                id: id,
                siteKey: "site_a",
                siteName: "测试源",
                videoId: videoId,
                title: title,
                lineName: lineName,
                episodeName: episodeName,
                episodeIndex: episodeIndex,
                sourceUrl: "https://remote.example/\(id).mp4",
                headers: ["Referer": "https://remote.example/"],
                status: status,
                filePath: filePath
            )
        }

        let ep10 = makeTask(id: "t10", episodeName: "第10集", episodeIndex: 9, filePath: "/offline/ep10.mp4")
        let ep2 = makeTask(id: "t2", episodeName: "第2集", episodeIndex: 1, filePath: "/offline/ep2.mp4")
        let ep1 = makeTask(id: "t1", episodeName: "第1集", episodeIndex: 0, filePath: "/offline/ep1.mp4")
        let ep3Downloading = makeTask(
            id: "t3",
            episodeName: "第3集",
            episodeIndex: 2,
            status: .downloading,
            filePath: "/offline/ep3.mp4.part"
        )
        let otherShow = makeTask(
            id: "other1",
            videoId: "vid_999",
            title: "另一部剧",
            episodeName: "第1集",
            episodeIndex: 0,
            filePath: "/offline/other1.mp4"
        )

        let plan = OfflineDownloadPlaylistBuilder.buildPlaybackPlan(
            selectedTask: ep2,
            allTasks: [ep10, ep2, ep1, ep3Downloading, otherShow],
            fileExists: { _ in true }
        )

        XCTAssertEqual(plan.lines.count, 1)
        XCTAssertEqual(plan.initialLineIndex, 0)
        XCTAssertEqual(plan.initialEpisodeIndex, 1, "Tapping Episode 2 must start at index 1 with Episode 10 next")
        XCTAssertEqual(plan.lines[0].episodes.map(\.name), ["第1集", "第2集", "第10集"])
        XCTAssertEqual(plan.lines[0].episodes.map(\.url), ["/offline/ep1.mp4", "/offline/ep2.mp4", "/offline/ep10.mp4"])
        XCTAssertTrue(plan.lines[0].episodes.allSatisfy { $0.headers.isEmpty }, "Local files must not attach remote headers")

        // Mixed-line unique episodes (Ep 1 from Line A, Ep 2 from Line B) merge into one continuous playlist.
        let mixedEp1 = makeTask(id: "m1", lineName: "线路A", episodeName: "第1集", episodeIndex: 0, filePath: "/offline/m1.mp4")
        let mixedEp2 = makeTask(id: "m2", lineName: "线路B", episodeName: "第2集", episodeIndex: 1, filePath: "/offline/m2.mp4")
        let mixedPlan = OfflineDownloadPlaylistBuilder.buildPlaybackPlan(
            selectedTask: mixedEp1,
            allTasks: [mixedEp2, mixedEp1],
            fileExists: { _ in true }
        )
        XCTAssertEqual(mixedPlan.lines.count, 1)
        XCTAssertEqual(mixedPlan.lines[0].name, "本地离线")
        XCTAssertEqual(mixedPlan.initialEpisodeIndex, 0)
        XCTAssertEqual(mixedPlan.lines[0].episodes.map(\.name), ["第1集", "第2集"])

        // Duplicate episodes across two distinct lines keep separate lines while preserving auto-next per line.
        let dupA1 = makeTask(id: "da1", lineName: "4K线路", episodeName: "第1集", episodeIndex: 0, filePath: "/offline/4k_1.mp4")
        let dupA2 = makeTask(id: "da2", lineName: "4K线路", episodeName: "第2集", episodeIndex: 1, filePath: "/offline/4k_2.mp4")
        let dupB1 = makeTask(id: "db1", lineName: "高清线路", episodeName: "第1集", episodeIndex: 0, filePath: "/offline/hd_1.mp4")
        let dupPlan = OfflineDownloadPlaylistBuilder.buildPlaybackPlan(
            selectedTask: dupA1,
            allTasks: [dupB1, dupA2, dupA1],
            fileExists: { _ in true }
        )
        XCTAssertEqual(dupPlan.lines.count, 2)
        XCTAssertEqual(dupPlan.initialLineIndex, 0)
        XCTAssertEqual(dupPlan.initialEpisodeIndex, 0)
        XCTAssertEqual(dupPlan.lines[0].name, "4K线路")
        XCTAssertEqual(dupPlan.lines[0].episodes.map(\.name), ["第1集", "第2集"])
    }

    func testCmsClientResolvePlayableStreamFastPathsLocalFilesOffline() async throws {
        let client = CmsClient()
        let spiderSite = CmsSite(
            key: "py_test_spider",
            name: "测试 Python 源",
            type: 3,
            api: "https://unreachable.invalid/spider.py"
        )
        let localEp = CmsEpisode(name: "第2集", url: "/tmp/marco_offline_ep2.mp4")
        let resolved = try await client.resolvePlayableStream(
            site: spiderSite,
            lineName: "本地离线",
            episode: localEp
        )
        XCTAssertFalse(resolved.isProxied)
        XCTAssertTrue(resolved.playableUrl.isFileURL)
        XCTAssertEqual(resolved.playableUrl.path, "/tmp/marco_offline_ep2.mp4")
        XCTAssertEqual(resolved.kernelLabel, "本地离线直放")
    }

    // MARK: - Bug 4: ChatGPT / Codex OAuth PKCE, Loopback Bridge & Responses SSE

    private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }

    func testCodexPkceAuthorizeUrlUsesLocalhost1455AndCliParams() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("marco_codex_pkce_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let storage = IOSStorageManager(storageDirectory: tempDir, keychain: InMemoryKeychainStore())
        defer {
            storage.flushPendingDiskWrites()
            try? FileManager.default.removeItem(at: tempDir)
        }

        let coord = AiOAuthCoordinator(storage: storage, passcodeGate: { true })

        // Both default (nil) and legacy marcomovie:// callback must normalize to http://localhost:1455/auth/callback
        // for the built-in Codex OAuth client ID so auth.openai.com renders the login page instead of raw error JSON.
        for suppliedCallback in [nil, "marcomovie://oauth/callback"] as [String?] {
            let req = try coord.buildPkceRequest(
                provider: .codex,
                callbackUrl: suppliedCallback,
                termsRiskConfirmed: true,
                isPrivateSpace: false
            )
            XCTAssertEqual(req.callbackUrl, "http://localhost:1455/auth/callback")
            XCTAssertEqual(req.callbackScheme, "marcomovie")
            XCTAssertEqual(req.authorizationUrl.host, "auth.openai.com")
            XCTAssertEqual(req.authorizationUrl.path, "/oauth/authorize")

            let comps = try XCTUnwrap(URLComponents(url: req.authorizationUrl, resolvingAgainstBaseURL: false))
            let query = Dictionary(uniqueKeysWithValues: (comps.queryItems ?? []).map { ($0.name, $0.value ?? "") })
            XCTAssertEqual(query["redirect_uri"], "http://localhost:1455/auth/callback")
            XCTAssertEqual(query["client_id"], "app_EMoamEEZ73f0CkXaXp7hrann")
            XCTAssertEqual(query["codex_cli_simplified_flow"], "true")
            XCTAssertEqual(query["originator"], "codex_cli_rs")
            XCTAssertEqual(query["id_token_add_organizations"], "true")
            XCTAssertEqual(query["code_challenge_method"], "S256")
            XCTAssertEqual(query["state"], req.state)
        }
    }

    private final class LockedUrlBox: @unchecked Sendable {
        private let lock = NSLock()
        private var url: URL?

        func set(_ value: URL) {
            lock.lock()
            url = value
            lock.unlock()
        }

        func get() -> URL? {
            lock.lock()
            defer { lock.unlock() }
            return url
        }
    }

    func testCodexLoopbackCallbackServerBridgesLocalhostToAppSchemeAndFiresCallback() async throws {
        let cbExp = expectation(description: "codex-loopback-callback")
        let capturedUrl = LockedUrlBox()

        let server = AiOAuthLoopbackCallbackServer(
            port: 0,
            redirectToAppScheme: "marcomovie://oauth/callback"
        ) { url in
            capturedUrl.set(url)
            cbExp.fulfill()
        }
        XCTAssertTrue(server.start(), "Loopback callback server must bind an ephemeral port")
        defer { server.stop() }
        XCTAssertGreaterThan(server.boundPort, 0)

        let delegate = NoRedirectDelegate()
        let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        let targetUrl = try XCTUnwrap(
            URL(string: "http://127.0.0.1:\(server.boundPort)/auth/callback?code=codex_code_99&state=st_abc")
        )
        let (_, resp) = try await session.marcoData(for: URLRequest(url: targetUrl))
        let http = try XCTUnwrap(resp as? HTTPURLResponse)
        XCTAssertEqual(http.statusCode, 302)
        XCTAssertEqual(
            http.value(forHTTPHeaderField: "Location"),
            "marcomovie://oauth/callback?code=codex_code_99&state=st_abc"
        )

        await fulfillment(of: [cbExp], timeout: 2.0)
        let gotUrl = capturedUrl.get()
        XCTAssertEqual(gotUrl?.path, "/auth/callback")
        XCTAssertTrue(gotUrl?.query?.contains("code=codex_code_99") == true)
        XCTAssertTrue(gotUrl?.query?.contains("state=st_abc") == true)
    }

    func testCodexJwtClaimsManualAuthJsonAndResponsesSseParser() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("marco_codex_jwt_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let storage = IOSStorageManager(storageDirectory: tempDir, keychain: InMemoryKeychainStore())
        defer {
            storage.flushPendingDiskWrites()
            try? FileManager.default.removeItem(at: tempDir)
        }

        let headerB64 = Data(#"{"alg":"RS256"}"#.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let payloadJson = #"{"email":"viewer@example.test","https://api.openai.com/auth":{"chatgpt_account_id":"acct_codex_777","chatgpt_plan_type":"plus"}}"#
        let payloadB64 = Data(payloadJson.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let fakeJwt = "\(headerB64).\(payloadB64).sig"

        let claims = AiOAuthCoordinator.extractCodexJwtClaims(idToken: fakeJwt, accessToken: fakeJwt)
        XCTAssertEqual(claims.email, "viewer@example.test")
        XCTAssertEqual(claims.accountId, "acct_codex_777")
        XCTAssertEqual(claims.planType, "plus")

        let coord = AiOAuthCoordinator(storage: storage, passcodeGate: { true })
        let authJson = #"{"tokens":{"access_token":"\#(fakeJwt)","refresh_token":"rt_codex_1","id_token":"\#(fakeJwt)"}}"#
        let bundle = try await coord.completeManualCodexInput(
            authJson,
            pendingRequest: nil,
            instanceId: "inst-codex-manual",
            termsRiskConfirmed: true,
            isPrivateSpace: false
        )
        XCTAssertEqual(bundle.providerId, "codex")
        XCTAssertEqual(bundle.apiBaseUrlOverride, AiOAuthCoordinator.codexBackendBaseUrl)
        XCTAssertEqual(bundle.accountLabel, "viewer@example.test (plus)")
        XCTAssertEqual(bundle.refreshToken, "rt_codex_1")

        XCTAssertTrue(AiService.isCodexBackendBaseUrl(AiOAuthCoordinator.codexBackendBaseUrl))
        XCTAssertFalse(AiService.isCodexBackendBaseUrl("https://api.openai.com/v1"))

        let sseBody = """
        event: response.output_text.delta
        data: {"type":"response.output_text.delta","delta":"OK"}

        event: response.output_text.delta
        data: {"type":"response.output_text.delta","delta":"!"}

        event: response.completed
        data: {"type":"response.completed","response":{"usage":{"input_tokens":11,"output_tokens":3}}}

        data: [DONE]
        """
        let parsed = try AiService.parseCodexResponsesPayload(sseBody, fallbackPromptChars: 12)
        XCTAssertEqual(parsed.text, "OK!")
        XCTAssertEqual(parsed.promptTokens, 11)
        XCTAssertEqual(parsed.completionTokens, 3)
    }

    // MARK: - Bug 5: Borderless Pure-Text Subtitles Size & Vertical Position Preferences

    func testPlaybackPreferencesSubtitleAppearanceClampingAndCodableDefaults() throws {
        // Legacy JSON without subtitle appearance keys must decode to safe defaults (20 pt, 0 pt offset).
        let legacyJson = Data(#"{"autoNext":true,"playSpeed":1.0}"#.utf8)
        let decodedLegacy = try JSONDecoder().decode(PlaybackPreferences.self, from: legacyJson)
        XCTAssertEqual(decodedLegacy.subtitleFontSize, PlaybackPreferences.subtitleDefaultFontSize, accuracy: 0.01)
        XCTAssertEqual(decodedLegacy.subtitleBottomOffsetPt, 0.0, accuracy: 0.01)

        // Clamping guards extreme/non-finite inputs cleanly.
        XCTAssertEqual(PlaybackPreferences.clampSubtitleFontSize(4.0), PlaybackPreferences.subtitleMinFontSize, accuracy: 0.01)
        XCTAssertEqual(PlaybackPreferences.clampSubtitleFontSize(99.0), PlaybackPreferences.subtitleMaxFontSize, accuracy: 0.01)
        XCTAssertEqual(PlaybackPreferences.clampSubtitleFontSize(.nan), PlaybackPreferences.subtitleDefaultFontSize, accuracy: 0.01)
        XCTAssertEqual(PlaybackPreferences.clampSubtitleBottomOffset(-500.0), PlaybackPreferences.subtitleMinBottomOffsetPt, accuracy: 0.01)
        XCTAssertEqual(PlaybackPreferences.clampSubtitleBottomOffset(999.0), PlaybackPreferences.subtitleMaxBottomOffsetPt, accuracy: 0.01)
        XCTAssertEqual(PlaybackPreferences.clampSubtitleBottomOffset(.infinity), 0.0, accuracy: 0.01)

        // Round-trip encoding preserves customized font size & vertical offset.
        var custom = PlaybackPreferences()
        custom.subtitleFontSize = 26.0
        custom.subtitleBottomOffsetPt = 48.0
        let encoded = try JSONEncoder().encode(custom)
        let roundTripped = try JSONDecoder().decode(PlaybackPreferences.self, from: encoded)
        XCTAssertEqual(roundTripped.subtitleFontSize, 26.0, accuracy: 0.01)
        XCTAssertEqual(roundTripped.subtitleBottomOffsetPt, 48.0, accuracy: 0.01)
    }
}
