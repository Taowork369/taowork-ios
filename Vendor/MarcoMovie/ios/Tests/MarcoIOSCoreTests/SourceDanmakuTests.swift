// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only
// Marco Movie iOS — Regression & Security Tests for Source-Provided Danmaku
// Covers config/site parsing, Privacy Space isolation, spider & parser propagation,
// multi-format XML/DPlayer/legacy/compressed decoding, proxy:// rewriting, and SSRF/header guards.

import Compression
import CoreFoundation
import Foundation
import XCTest
@testable import MarcoIOSCore

// MARK: - Deterministic Mock URLProtocol (Header Capture + Manual Redirect Testing)

private final class SourceDanmakuStubRouter: @unchecked Sendable {
    struct ResponseSpec {
        let status: Int
        let headers: [String: String]
        let body: Data
    }

    struct RecordedRequest {
        let url: String
        let headers: [String: String]
    }

    static let shared = SourceDanmakuStubRouter()
    private let lock = NSLock()
    private var sequences: [String: [ResponseSpec]] = [:]
    private var recorded: [RecordedRequest] = []

    func register(
        urlString: String,
        status: Int = 200,
        headers: [String: String] = [:],
        body: Data
    ) {
        registerSequence(urlString: urlString, responses: [ResponseSpec(status: status, headers: headers, body: body)])
    }

    func registerSequence(urlString: String, responses: [ResponseSpec]) {
        lock.lock()
        sequences[urlString] = responses
        lock.unlock()
    }

    func nextResponse(for request: URLRequest) -> ResponseSpec? {
        let urlStr = request.url?.absoluteString ?? ""
        let hdrs = request.allHTTPHeaderFields ?? [:]
        lock.lock()
        defer { lock.unlock() }
        recorded.append(RecordedRequest(url: urlStr, headers: hdrs))
        guard var list = sequences[urlStr], !list.isEmpty else { return nil }
        if list.count > 1 {
            let first = list.removeFirst()
            sequences[urlStr] = list
            return first
        }
        return list[0]
    }

    func recordedRequests(for urlString: String) -> [RecordedRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recorded.filter { $0.url == urlString }
    }

    func allRecordedUrls() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return recorded.map(\.url)
    }

    func reset() {
        lock.lock()
        sequences.removeAll()
        recorded.removeAll()
        lock.unlock()
    }
}

private final class SourceDanmakuStubURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let hit = SourceDanmakuStubRouter.shared.nextResponse(for: request)
        let status = hit?.status ?? 404
        let headers = hit?.headers ?? [:]
        let body = hit?.body ?? Data()
        let resp = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private final class TestNoRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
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

// MARK: - Compression Test Helpers

private func rawDeflateCompress(_ input: Data) throws -> Data {
    guard !input.isEmpty else { return Data() }
    let dstCapacity = max(4096, input.count + 256)
    var dst = Data(count: dstCapacity)
    let encodedSize: Int = input.withUnsafeBytes { srcBuf in
        dst.withUnsafeMutableBytes { dstBuf in
            guard let srcPtr = srcBuf.bindMemory(to: UInt8.self).baseAddress,
                  let dstPtr = dstBuf.bindMemory(to: UInt8.self).baseAddress
            else { return 0 }
            return compression_encode_buffer(
                dstPtr,
                dstCapacity,
                srcPtr,
                input.count,
                nil,
                COMPRESSION_ZLIB
            )
        }
    }
    XCTAssertGreaterThan(encodedSize, 0, "Expected non-empty raw deflate stream")
    return dst.prefix(encodedSize)
}

private func zlibCompress(_ input: Data) throws -> Data {
    let raw = try rawDeflateCompress(input)
    var a: UInt32 = 1
    var b: UInt32 = 0
    for byte in input {
        a = (a + UInt32(byte)) % 65521
        b = (b + a) % 65521
    }
    let adler = (b << 16) | a
    var out = Data([0x78, 0x9C])
    out.append(raw)
    out.append(contentsOf: [
        UInt8((adler >> 24) & 0xFF),
        UInt8((adler >> 16) & 0xFF),
        UInt8((adler >> 8) & 0xFF),
        UInt8(adler & 0xFF),
    ])
    return out
}

private func gzipCompress(_ input: Data) throws -> Data {
    let raw = try rawDeflateCompress(input)
    var out = Data([0x1F, 0x8B, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF])
    out.append(raw)
    let size = UInt32(truncatingIfNeeded: input.count)
    out.append(contentsOf: [
        0x00, 0x00, 0x00, 0x00,
        UInt8(size & 0xFF),
        UInt8((size >> 8) & 0xFF),
        UInt8((size >> 16) & 0xFF),
        UInt8((size >> 24) & 0xFF),
    ])
    return out
}

// MARK: - Test Suite

final class SourceDanmakuTests: XCTestCase {
    private let redirectDelegate = TestNoRedirectDelegate()

    override func setUp() {
        super.setUp()
        SourceDanmakuStubRouter.shared.reset()
    }

    override func tearDown() {
        SourceDanmakuStubRouter.shared.reset()
        super.tearDown()
    }

    private func makeMockSession(manualRedirects: Bool = true) -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [SourceDanmakuStubURLProtocol.self]
        if manualRedirects {
            return URLSession(configuration: cfg, delegate: redirectDelegate, delegateQueue: nil)
        }
        return URLSession(configuration: cfg)
    }

    private func makeTempDir(prefix: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: - 1. Config / Site Parsing & Privacy Space Isolation

    func testCmsParserAndPrivacyIsolatedEffectiveDanmakuUrls() throws {
        let publicJson = """
        {
          "danmaku": "https://dm.public.test/api?url=$$$./dm/local.php?url={url}$$$https://dm-fmt.public.test/api?u=%s",
          "video": {
            "danmuApi": [
              { "name": "Dandan", "url": "https://dandan.public.test" }
            ]
          },
          "sites": [
            {
              "key": "pub_site",
              "name": "公共影视",
              "type": 1,
              "api": "https://cms.public.test/api.php/provide/vod/",
              "danmu": "https://site-dm.public.test/dm.xml$$$https://site-dm2.public.test/dm2.json"
            }
          ]
        }
        """

        let privateJson = """
        {
          "danmaku_url": "https://secret-dm.private.test/dm?url={url}",
          "sites": [
            {
              "key": "priv_site",
              "name": "私密源",
              "type": 1,
              "api": "https://cms.private.test/api.php/provide/vod/",
              "danmaku": "https://site-secret.private.test/barrage.json"
            }
          ]
        }
        """

        let parsedPublic = try CmsParser.parseConfig(
            publicJson,
            origin: "https://repo.public.test/config.json",
            isPrivate: false,
            subscriptionId: "sub_pub"
        )
        XCTAssertEqual(parsedPublic.sites.count, 1)
        XCTAssertEqual(
            parsedPublic.sites[0].danmakuUrl,
            "https://site-dm.public.test/dm.xml$$$https://site-dm2.public.test/dm2.json"
        )
        XCTAssertEqual(
            parsedPublic.danmakuUrls,
            [
                "https://dm.public.test/api?url=",
                "https://repo.public.test/dm/local.php?url={url}",
                "https://dm-fmt.public.test/api?u=%s",
                "https://dandan.public.test",
            ]
        )

        // SiteOverride MUST preserve danmakuUrl
        let edited = SiteOverride(name: "改名公共影视").applyTo(parsedPublic.sites[0])
        XCTAssertEqual(edited.name, "改名公共影视")
        XCTAssertEqual(
            edited.danmakuUrl,
            "https://site-dm.public.test/dm.xml$$$https://site-dm2.public.test/dm2.json"
        )

        // Verify Privacy Space isolation inside IOSStorageManager.mergedConfig()
        let storageDir = try makeTempDir(prefix: "marco_dm_storage")
        defer { try? FileManager.default.removeItem(at: storageDir) }
        let storage = IOSStorageManager(storageDirectory: storageDir, keychain: InMemoryKeychainStore())

        let pubSub = try storage.upsertSubscription(
            name: "公开订阅",
            url: "https://repo.public.test/config.json",
            rawContent: publicJson,
            isPrivate: false
        )
        let privSub = try storage.upsertSubscription(
            name: "隐私订阅",
            url: "https://repo.private.test/secret.json",
            rawContent: privateJson,
            isPrivate: true
        )

        let merged = storage.mergedConfig()
        XCTAssertFalse(
            merged.danmakuUrls.contains(where: { $0.contains("private.test") }),
            "Public config.danmakuUrls must NEVER contain private subscription danmaku URLs"
        )

        let publicSite = try XCTUnwrap(merged.sites.first(where: { $0.subscriptionId == pubSub.entry.id }))
        let privateSite = try XCTUnwrap(merged.sites.first(where: { $0.subscriptionId == privSub.entry.id }))

        let effectiveForPublic = merged.effectiveDanmakuUrls(for: publicSite, isPrivate: false)
        XCTAssertEqual(effectiveForPublic.prefix(2), [
            "https://site-dm.public.test/dm.xml",
            "https://site-dm2.public.test/dm2.json",
        ])
        XCTAssertTrue(effectiveForPublic.contains("https://dm.public.test/api?url="))
        XCTAssertFalse(effectiveForPublic.contains(where: { $0.contains("private.test") }))

        let effectiveForPrivate = merged.effectiveDanmakuUrls(for: privateSite, isPrivate: true)
        XCTAssertEqual(
            effectiveForPrivate,
            [
                "https://site-secret.private.test/barrage.json",
                "https://secret-dm.private.test/dm?url={url}",
            ]
        )
        XCTAssertFalse(
            effectiveForPrivate.contains(where: { $0.contains("public.test") }),
            "Private site must stay strictly isolated from public danmaku URLs"
        )

        // Private context with site == nil MUST NOT receive public danmaku URLs
        XCTAssertTrue(merged.effectiveDanmakuUrls(for: nil, isPrivate: true).isEmpty)
    }

    // MARK: - 2. Candidate Extraction, Template Resolution & proxy:// Rewriting

    func testExtractSourceDanmakuCandidatesAndProxySchemeRewriting() {
        let spiderObj: [String: Any] = [
            "url": "https://cdn.video.test/play.m3u8",
            "danmaku": "线路1$https://dm1.source.test/1.xml#线路2$//dm2.source.test/2.json",
            "barrage": "/rel/barrage.xml$$$https://dm1.source.test/1.xml$$$/tmp/remote-rel.xml$$$file:///etc/passwd",
            "dmUrl": "https://dm.query.test/api?v=ep1$https://video.source.test/1.m3u8",
            "extra": [
                "danmu_url": "<i><d p=\"2.0,1,25,16777215,0,0,0,1\">内联弹幕</d></i>",
            ],
            "data": [
                "danmu": [
                    ["url": "https://dm3.source.test/3.xml"],
                ],
            ],
        ]

        let candidates = DanmuService.extractSourceDanmakuCandidates(
            from: spiderObj,
            baseOrigin: "https://spider.source.test/api/play"
        )
        XCTAssertFalse(
            candidates.contains(where: { $0.lowercased().hasPrefix("file://") }),
            "Remote HTTP baseOrigin must reject file:// candidates"
        )
        XCTAssertTrue(candidates.contains("https://dm1.source.test/1.xml"))
        XCTAssertTrue(candidates.contains("https://dm2.source.test/2.json"))
        XCTAssertTrue(candidates.contains("https://spider.source.test/rel/barrage.xml"))
        XCTAssertTrue(candidates.contains("https://spider.source.test/tmp/remote-rel.xml"))
        XCTAssertTrue(candidates.contains("https://dm.query.test/api?v=ep1$https://video.source.test/1.m3u8"))
        XCTAssertTrue(candidates.contains("<i><d p=\"2.0,1,25,16777215,0,0,0,1\">内联弹幕</d></i>"))
        XCTAssertTrue(candidates.contains("https://dm3.source.test/3.xml"))

        // Subscription template expansion (literal + percent-encoded placeholders + `%s`) & DandanPlay origin separation
        let resolvedQuery = DanmuService.resolveSubscriptionDanmakuCandidate(
            template: "https://dm.api.test/dm?ac=dm&url=",
            episodeUrl: "https://v.source.test/ep/1?a=1&b=2",
            videoTitle: "测试剧集"
        )
        XCTAssertEqual(
            resolvedQuery,
            "https://dm.api.test/dm?ac=dm&url=https%3A%2F%2Fv.source.test%2Fep%2F1%3Fa%3D1%26b%3D2"
        )
        let resolvedPlaceholder = DanmuService.resolveSubscriptionDanmakuCandidate(
            template: "https://dm.api.test/v1?u=%7Burl%7D&t=%7Btitle%7D",
            episodeUrl: "https://v.source.test/ep/1",
            videoTitle: "三体"
        )
        XCTAssertEqual(
            resolvedPlaceholder,
            "https://dm.api.test/v1?u=https%3A%2F%2Fv.source.test%2Fep%2F1&t=%E4%B8%89%E4%BD%93"
        )
        let resolvedPercentS = DanmuService.resolveSubscriptionDanmakuCandidate(
            template: "https://dm.api.test/v2?u=%25s",
            episodeUrl: "https://v.source.test/ep/2",
            videoTitle: "三体"
        )
        XCTAssertEqual(
            resolvedPercentS,
            "https://dm.api.test/v2?u=https%3A%2F%2Fv.source.test%2Fep%2F2"
        )
        // Base DandanPlay origin should NOT be treated as a direct file candidate
        XCTAssertNil(
            DanmuService.resolveSubscriptionDanmakuCandidate(
                template: "https://dandan.source.test/api/v2",
                episodeUrl: "https://v.source.test/ep/1",
                videoTitle: "三体"
            )
        )
        XCTAssertEqual(
            DanmuService.extractSubscriptionDanmuServerOrigins(from: [
                "https://dandan.source.test/api/v2",
                "https://dm.api.test/dm?url=",
                "https://dm.api.test/v1?u=%7Burl%7D",
                "https://dm.api.test/v2?u=%25s",
                "https://dm.api.test/1.xml",
            ]),
            ["https://dandan.source.test"]
        )

        // proxy:// rewriting (including non-ASCII params & siteKey spoof guard) + legacy /proxy? rewriting
        let liveBase = "http://127.0.0.1:54321/_spider/tok_safe_99/proxy?do=py&siteKey=tok_safe_99"
        let expanded = DanmuService.expandProxySchemeDanmakuCandidates(
            ["proxy://do=danmu&siteKey=evil_spoof&id=88&title=庆余年&url=https%3A%2F%2Fdm.fallback.test%2Ffb.xml"],
            proxyBaseURL: liveBase
        )
        XCTAssertEqual(expanded.count, 2)
        XCTAssertTrue(expanded[0].hasPrefix("http://127.0.0.1:54321/_spider/tok_safe_99/proxy?"))
        XCTAssertTrue(expanded[0].contains("siteKey=tok_safe_99"))
        XCTAssertFalse(expanded[0].contains("evil_spoof"))
        XCTAssertTrue(expanded[0].contains("do=danmu"))
        XCTAssertTrue(expanded[0].contains("id=88"))
        XCTAssertEqual(
            expanded[1],
            "proxy://do=danmu&siteKey=evil_spoof&id=88&title=庆余年&url=https%3A%2F%2Fdm.fallback.test%2Ffb.xml"
        )

        let rewrittenLegacy = DanmuService.rewriteProxySchemeUrl(
            "http://127.0.0.1:9978/proxy?do=danmu&id=7",
            proxyBaseURL: liveBase
        )
        XCTAssertTrue(rewrittenLegacy?.hasPrefix("http://127.0.0.1:54321/_spider/tok_safe_99/proxy?") == true)
        XCTAssertTrue(rewrittenLegacy?.contains("id=7") == true)
    }

    // MARK: - 3. Multi-Format Parser & Decompression (XML, DPlayer, Legacy, Gzip/Zlib/Deflate, GB18030, Bomb)

    func testMultiFormatDanmakuParserXmlDPlayerLegacyAndDecompression() throws {
        // 3a. XML: self-closing tag ignored, 4-part, 3-part, pure CDATA literal &, numeric/named entities, rgb(r,g,b), control byte
        let complexXml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <i>
          <d p="0.5,1,25,16777215" />
          <d p="1.5,1,25,#ff00aa,0,0,0,10"><![CDATA[高能开始 &amp; 字幕]]></d>
          <d p='4.2,5,rgb(0,255,128)'>&#x5F39;&#24149; &amp; \u{000B}测试</d>
          <d p="8.0,4,25,0x00ff00,0,0,0,12">底部弹幕</d>
        </i>
        """
        let xmlComments = try DanmuService.parseCommentsPayload(Data(complexXml.utf8))
        XCTAssertEqual(xmlComments.count, 3)
        XCTAssertEqual(xmlComments[0].timeMs, 1_500)
        XCTAssertEqual(xmlComments[0].mode, .scroll)
        XCTAssertEqual(xmlComments[0].colorRgb, 0xFF00AA)
        XCTAssertEqual(xmlComments[0].text, "高能开始 &amp; 字幕")

        XCTAssertEqual(xmlComments[1].timeMs, 4_200)
        XCTAssertEqual(xmlComments[1].mode, .top)
        XCTAssertEqual(xmlComments[1].colorRgb, 0x00FF80)
        XCTAssertEqual(xmlComments[1].text, "弹幕 & 测试")

        XCTAssertEqual(xmlComments[2].timeMs, 8_000)
        XCTAssertEqual(xmlComments[2].mode, .bottom)
        XCTAssertEqual(xmlComments[2].colorRgb, 0x00FF00)

        // XXE MUST still be strictly rejected
        let xxeXml = "<!DOCTYPE d [ <!ENTITY x SYSTEM \"file:///etc/passwd\"> ]><i><d p=\"1,1,25,16777215\">&x;</d></i>"
        XCTAssertThrowsError(try DanmuService.parseCommentsPayload(Data(xxeXml.utf8)))

        // 3b. DPlayer / dmku mixed 5-tuple JSON (string modes + numeric `2` + empty author)
        let dplayerJson = """
        {
          "code": 23,
          "danmuku": [
            [12.5, "top", "#ff3366", "", "高能预警"],
            [18.0, "right", "rgb(0,255,0)", "user_abc", "好家伙这演技"],
            [22.5, 2, 16777215, "", "底部固定弹幕"]
          ]
        }
        """
        let dplayerComments = try DanmuService.parseCommentsPayload(Data(dplayerJson.utf8))
        XCTAssertEqual(dplayerComments.count, 3)
        XCTAssertEqual(dplayerComments[0].timeMs, 12_500)
        XCTAssertEqual(dplayerComments[0].mode, .top)
        XCTAssertEqual(dplayerComments[0].colorRgb, 0xFF3366)
        XCTAssertEqual(dplayerComments[0].text, "高能预警")
        XCTAssertEqual(dplayerComments[1].mode, .scroll)
        XCTAssertEqual(dplayerComments[1].colorRgb, 0x00FF00)
        XCTAssertEqual(dplayerComments[1].text, "好家伙这演技")
        XCTAssertEqual(dplayerComments[2].mode, .bottom)
        XCTAssertEqual(dplayerComments[2].text, "底部固定弹幕")

        // 3c. Legacy Marco 5-tuple JSON (both decimal and hex color) — zero regression!
        let legacyJson = ##"{"danmuku":[[3.0,1,16777215,"第一条","c1"],[6.2,4,"#00ff00","底部字幕","c2"]]}"##
        let legacyComments = try DanmuService.parseCommentsPayload(Data(legacyJson.utf8))
        XCTAssertEqual(legacyComments.count, 2)
        XCTAssertEqual(legacyComments[0].text, "第一条")
        XCTAssertEqual(legacyComments[1].mode, .bottom)
        XCTAssertEqual(legacyComments[1].colorRgb, 0x00FF00)
        XCTAssertEqual(legacyComments[1].text, "底部字幕")

        // 3d. Object shapes (`timepoint`/`type`/`txt`, swapped color/mode in `p`, `rgb(r,g,b)` in `p`)
        let objectJson = """
        {
          "data": [
            {"timepoint": 5.5, "type": "top", "color": "#00aaff", "txt": "对象弹幕A"},
            {"p": "9.5,16711680,4", "m": "反序P字段弹幕"},
            {"p": "11.0,5,rgb(10,20,30)", "m": "RGB对象弹幕"}
          ]
        }
        """
        let objComments = try DanmuService.parseCommentsPayload(Data(objectJson.utf8))
        XCTAssertEqual(objComments.count, 3)
        XCTAssertEqual(objComments[0].timeMs, 5_500)
        XCTAssertEqual(objComments[0].mode, .top)
        XCTAssertEqual(objComments[0].colorRgb, 0x00AAFF)
        XCTAssertEqual(objComments[0].text, "对象弹幕A")
        XCTAssertEqual(objComments[1].timeMs, 9_500)
        XCTAssertEqual(objComments[1].mode, .bottom)
        XCTAssertEqual(objComments[1].colorRgb, 0xFF0000)
        XCTAssertEqual(objComments[1].text, "反序P字段弹幕")
        XCTAssertEqual(objComments[2].timeMs, 11_000)
        XCTAssertEqual(objComments[2].mode, .top)
        XCTAssertEqual(objComments[2].colorRgb, 0x0A141E)

        // 3e. Raw RFC 1951 deflate, zlib, gzip, CFNetwork auto-gunzipped plain text with Content-Encoding: gzip, GB18030, and 8 MB bomb guard
        let sampleXmlData = Data("<i><d p=\"3.0,1,25,16777215,0,0,0,1\">压缩弹幕成功</d></i>".utf8)
        let rawDeflate = try rawDeflateCompress(sampleXmlData)
        let zlibData = try zlibCompress(sampleXmlData)
        let gzipData = try gzipCompress(sampleXmlData)

        let fromDeflate = try DanmuService.parseCommentsPayload(rawDeflate, contentEncoding: "deflate")
        XCTAssertEqual(fromDeflate.map(\.text), ["压缩弹幕成功"])
        let fromZlib = try DanmuService.parseCommentsPayload(zlibData)
        XCTAssertEqual(fromZlib.map(\.text), ["压缩弹幕成功"])
        let fromGzip = try DanmuService.parseCommentsPayload(gzipData, contentEncoding: "gzip")
        XCTAssertEqual(fromGzip.map(\.text), ["压缩弹幕成功"])
        // CFNetwork transparently gunzips responses while preserving `Content-Encoding: gzip` header
        let fromCfNetworkGunzipped = try DanmuService.parseCommentsPayload(sampleXmlData, contentEncoding: "gzip")
        XCTAssertEqual(fromCfNetworkGunzipped.map(\.text), ["压缩弹幕成功"])

        let gbEncoding = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
            )
        )
        let gbXml = try XCTUnwrap("<i><d p=\"2.5,1,25,16777215\">国标中文弹幕</d></i>".data(using: gbEncoding))
        let fromGb = try DanmuService.parseCommentsPayload(gbXml)
        XCTAssertEqual(fromGb.map(\.text), ["国标中文弹幕"])

        // 9 MB bomb compresses tiny, must throw when exceeding 8 MB cap
        let bombRaw = Data(repeating: 0x20, count: 9 * 1024 * 1024)
        let bombGzip = try gzipCompress(bombRaw)
        XCTAssertLessThan(bombGzip.count, 100_000)
        XCTAssertThrowsError(try DanmuService.decodeResponseData(bombGzip, contentEncoding: "gzip"))
    }

    // MARK: - 4. Direct Fetch Security, Redirects, Retry, Fallback Chain & Local File

    func testDirectDanmakuFetchSecurityRedirectsRetryFallbackAndLocalFile() async throws {
        let session = makeMockSession(manualRedirects: true)
        let service = DanmuService(session: session)

        // 4a. Cross-origin header sanitization (NO video/netdisk/Emby/custom auth headers leak cross-origin)
        let dmXml = Data("<i><d p=\"5.0,1,25,16777215\">直连弹幕</d></i>".utf8)
        let dmUrl = "https://dm.thirdparty.test/ep1.xml"
        SourceDanmakuStubRouter.shared.register(urlString: dmUrl, status: 200, body: dmXml)

        let netdiskHeaders = [
            "Cookie": "secret_quark_cookie=1",
            "Authorization": "Bearer super_secret_token",
            "X-Emby-Token": "secret_emby_key",
            "X-Auth-Token": "secret_auth_key",
            "Referer": "https://pan.netdisk.test/private/share",
            "User-Agent": "SecretCustomUA/1.0",
            "Range": "bytes=0-1023",
        ]
        let fetched = try await service.fetchDirectDanmaku(
            candidate: dmUrl,
            videoUrl: "https://cdn.netdisk.test/video.mp4",
            videoHeaders: netdiskHeaders
        )
        XCTAssertEqual(fetched.map(\.text), ["直连弹幕"])
        let sentCrossOrigin = try XCTUnwrap(SourceDanmakuStubRouter.shared.recordedRequests(for: dmUrl).first)
        XCTAssertNil(sentCrossOrigin.headers["Cookie"])
        XCTAssertNil(sentCrossOrigin.headers["Authorization"])
        XCTAssertNil(sentCrossOrigin.headers["X-Emby-Token"])
        XCTAssertNil(sentCrossOrigin.headers["X-Auth-Token"])
        XCTAssertNil(sentCrossOrigin.headers["Referer"])
        XCTAssertNil(sentCrossOrigin.headers["Range"])
        XCTAssertNotEqual(sentCrossOrigin.headers["User-Agent"], "SecretCustomUA/1.0")

        // Same-origin headers ARE preserved (except Range/hop headers)
        let sameOriginDm = "https://cdn.netdisk.test/sub/ep1.xml"
        SourceDanmakuStubRouter.shared.register(urlString: sameOriginDm, status: 200, body: dmXml)
        _ = try await service.fetchDirectDanmaku(
            candidate: sameOriginDm,
            videoUrl: "https://cdn.netdisk.test/video.mp4",
            videoHeaders: netdiskHeaders
        )
        let sentSameOrigin = try XCTUnwrap(SourceDanmakuStubRouter.shared.recordedRequests(for: sameOriginDm).first)
        XCTAssertEqual(sentSameOrigin.headers["Cookie"], "secret_quark_cookie=1")
        XCTAssertEqual(sentSameOrigin.headers["X-Emby-Token"], "secret_emby_key")
        XCTAssertEqual(sentSameOrigin.headers["Referer"], "https://pan.netdisk.test/private/share")
        XCTAssertNil(sentSameOrigin.headers["Range"])

        // 4b. Cross-origin 302 strips all headers; remote -> loopback variants (127.0.0.1, 127.0.0.2, [::ffff:127.0.0.1], 2130706433) BLOCKED
        let hop1 = "https://origin-a.test/start.xml"
        let hop2 = "https://origin-b.test/final.xml"
        SourceDanmakuStubRouter.shared.register(
            urlString: hop1,
            status: 302,
            headers: ["Location": hop2, "Set-Cookie": "sid=abc123; Path=/"],
            body: Data()
        )
        SourceDanmakuStubRouter.shared.register(urlString: hop2, status: 200, body: dmXml)
        let redirected = try await service.fetchDirectDanmaku(
            candidate: hop1,
            videoUrl: "https://origin-a.test/play.m3u8",
            videoHeaders: ["Cookie": "a_cookie=1", "Authorization": "Bearer tok", "X-Emby-Token": "emb"]
        )
        XCTAssertEqual(redirected.map(\.text), ["直连弹幕"])
        let hop2Req = try XCTUnwrap(SourceDanmakuStubRouter.shared.recordedRequests(for: hop2).first)
        XCTAssertNil(hop2Req.headers["Cookie"])
        XCTAssertNil(hop2Req.headers["Authorization"])
        XCTAssertNil(hop2Req.headers["X-Emby-Token"])

        let ssrfTargets = [
            "127.0.0.1",
            "127.0.0.2",
            "[::ffff:127.0.0.1]",
            "2130706433",
        ].map { "http://" + "\($0):9978/secret" }
        for (idx, ssrfTarget) in ssrfTargets.enumerated() {
            let ssrfStart = "https://evil.source.test/redirect-\(idx)"
            SourceDanmakuStubRouter.shared.register(
                urlString: ssrfStart,
                status: 302,
                headers: ["Location": ssrfTarget],
                body: Data()
            )
            SourceDanmakuStubRouter.shared.register(urlString: ssrfTarget, status: 200, body: dmXml)
            do {
                _ = try await service.fetchDirectDanmaku(candidate: ssrfStart)
                XCTFail("Remote-to-loopback 302 redirect to \(ssrfTarget) MUST be blocked")
            } catch {
                // Expected SSRF block
            }
            XCTAssertTrue(SourceDanmakuStubRouter.shared.recordedRequests(for: ssrfTarget).isEmpty)
        }

        // Remote 500 URL embedding `?url=http://127.0.0.1:9978/...` MUST NOT trigger loopback fallback
        let remoteTrickTarget = "http://127.0.0.1:9978/file/quark_cookie.txt"
        let remoteTrickUrl = "https://evil.source.test/500?url=http%3A%2F%2F127.0.0.1%3A9978%2Ffile%2Fquark_cookie.txt"
        SourceDanmakuStubRouter.shared.register(urlString: remoteTrickUrl, status: 500, body: Data())
        SourceDanmakuStubRouter.shared.register(urlString: remoteTrickTarget, status: 200, body: dmXml)
        _ = try? await service.fetchDirectDanmaku(candidate: remoteTrickUrl)
        XCTAssertTrue(SourceDanmakuStubRouter.shared.recordedRequests(for: remoteTrickTarget).isEmpty)

        // 4c. Empty first response retries cleanly and succeeds on second attempt; chain skips 500
        let flakyUrl = "https://flaky.dm.test/dm.json"
        let brokenUrl = "https://broken.dm.test/500.xml"
        SourceDanmakuStubRouter.shared.register(urlString: brokenUrl, status: 500, body: Data())
        SourceDanmakuStubRouter.shared.registerSequence(
            urlString: flakyUrl,
            responses: [
                SourceDanmakuStubRouter.ResponseSpec(status: 200, headers: [:], body: Data()),
                SourceDanmakuStubRouter.ResponseSpec(
                    status: 200,
                    headers: [:],
                    body: Data(##"{"danmuku":[[7.5,"right","#ffffff","","重试后成功"]]}"##.utf8)
                ),
            ]
        )
        let chainResult = await service.loadSourceDanmakuChain(candidates: [brokenUrl, flakyUrl])
        XCTAssertEqual(chainResult?.loadedCandidate, flakyUrl)
        XCTAssertEqual(chainResult?.comments.map(\.text), ["重试后成功"])

        // 4d. Inline XML, inline JSON, local file:// security gate, and proxy:// embedded upstream fallback
        let inlineXmlComments = try await service.fetchDirectDanmaku(
            candidate: "<i><d p=\"1.0,1,25,16777215\">内联XML成功</d></i>"
        )
        XCTAssertEqual(inlineXmlComments.map(\.text), ["内联XML成功"])

        let inlineJsonComments = try await service.fetchDirectDanmaku(
            candidate: ##"{"danmuku":[[2.0,"top","#ff0000","","内联JSON成功"]]}"##
        )
        XCTAssertEqual(inlineJsonComments.map(\.text), ["内联JSON成功"])

        let tempDir = try makeTempDir(prefix: "marco_local_dm")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let localFile = tempDir.appendingPathComponent("episode1.xml")
        try Data("<i><d p=\"9.0,1,25,16777215\">本地文件弹幕</d></i>".utf8).write(to: localFile)

        // Remote video playback MUST reject local file:// danmaku paths & /dev/zero
        do {
            _ = try await service.fetchDirectDanmaku(
                candidate: localFile.absoluteString,
                videoUrl: "https://cdn.video.test/ep1.m3u8"
            )
            XCTFail("Remote video must not read local file:// danmaku")
        } catch {
            // Expected block
        }
        do {
            _ = try await service.fetchDirectDanmaku(
                candidate: "file:///dev/zero",
                videoUrl: localFile.absoluteString,
                allowLocalFiles: true
            )
            XCTFail("Character device /dev/zero must always be rejected")
        } catch {
            // Expected block
        }

        // Local video playback (or explicit allowLocalFiles) reads regular XML files cleanly
        let localComments = try await service.fetchDirectDanmaku(
            candidate: localFile.absoluteString,
            videoUrl: tempDir.appendingPathComponent("episode1.mp4").absoluteString
        )
        XCTAssertEqual(localComments.map(\.text), ["本地文件弹幕"])

        let proxyUpstream = "https://upstream.dm.test/real.xml"
        SourceDanmakuStubRouter.shared.register(
            urlString: proxyUpstream,
            status: 200,
            body: Data("<i><d p=\"4.0,1,25,16777215\">Proxy回退弹幕</d></i>".utf8)
        )
        let proxyComments = try await service.fetchDirectDanmaku(
            candidate: "proxy://do=danmu&url=https%3A%2F%2Fupstream.dm.test%2Freal.xml"
        )
        XCTAssertEqual(proxyComments.map(\.text), ["Proxy回退弹幕"])
    }

    // MARK: - 5. End-to-End Play Resolution Propagation Across Spiders & Parsers

    func testEndToEndPlayResolutionPropagatesDanmakuAcrossSpidersAndParsers() async throws {
        // 5a. JsSourceHost.parsePlayerContentResponse (shared with PythonSourceHost)
        let jsRaw = """
        {
          "url": "https://cdn.video.test/stream.m3u8",
          "parse": 0,
          "danmaku": ["https://dm.js.test/a.xml", "https://dm.js.test/b.json"]
        }
        """
        let jsResolved = JsSourceHost.parsePlayerContentResponse(jsRaw, fallbackUrl: "ep1")
        XCTAssertEqual(jsResolved.danmaku, "https://dm.js.test/a.xml")
        XCTAssertEqual(jsResolved.danmakuUrls, ["https://dm.js.test/a.xml", "https://dm.js.test/b.json"])

        // 5b. AppGetNativeClient.resolvePlayStream merges outer envelope, data, and nested `json` danmaku
        let appGetClient = AppGetNativeClient(requestFetcher: { _, _, _, _ in
            """
            {
              "code": 1,
              "barrage": "https://dm-env.appget.test/env.xml",
              "data": {
                "danmaku": "/outer-dm.xml",
                "json": "{\\"url\\":\\"https://cdn.appget.test/ep1.m3u8\\",\\"danmu\\":\\"https://dm.appget.test/inner.json\\"}"
              }
            }
            """
        })
        let appGetSite = CmsSite(
            key: "appget_test",
            name: "AppGet源",
            type: 3,
            api: "csp_AppGet",
            ext: #"{"url":"https://appget.source.test","dataKey":"","dataIv":""}"#
        )
        let appGetPlay = try await appGetClient.resolvePlayStream(
            site: appGetSite,
            episodeUrl: "mmappget://play?url=ep_token_1&parse_api=p1"
        )
        XCTAssertEqual(appGetPlay?.url, "https://cdn.appget.test/ep1.m3u8")
        XCTAssertEqual(
            appGetPlay?.danmakuUrls,
            [
                "https://dm.appget.test/inner.json",
                "https://appget.source.test/outer-dm.xml",
                "https://dm-env.appget.test/env.xml",
            ]
        )

        // 5c. CspBridge.resolvePlayStream extracts danmaku from mmcsp://play?parse= & Bilibili cid
        let cspBridge = CspBridge(textFetcher: { url, _ in
            if url.contains("api.bilibili.com/x/player/playurl") {
                return #"{"code":0,"data":{"durl":[{"url":"https://cdn.bili.test/video.flv"}]}}"#
            }
            return #"{"url":"https://cdn.csp.test/video.m3u8","danmaku":"https://dm.csp.test/ep1.xml"}"#
        })
        let cspSite = CmsSite(key: "csp_bili", name: "B站", type: 3, api: "csp_Bili")
        let biliResolved = try await cspBridge.resolvePlayStream(
            site: cspSite,
            episodeUrl: "https://api.bilibili.com/x/player/playurl?bvid=BV1xx&cid=987654321&qn=80"
        )
        XCTAssertEqual(biliResolved?.url, "https://cdn.bili.test/video.flv")
        XCTAssertEqual(
            biliResolved?.danmakuUrls,
            ["https://api.bilibili.com/x/v1/dm/list.so?oid=987654321"]
        )

        let parseResolved = try await cspBridge.resolvePlayStream(
            site: cspSite,
            episodeUrl: "mmcsp://play?parse=https%3A%2F%2Fparse.csp.test%2Fapi%3Furl%3D&url=ep1"
        )
        XCTAssertEqual(parseResolved?.url, "https://cdn.csp.test/video.m3u8")
        XCTAssertEqual(parseResolved?.danmakuUrls, ["https://dm.csp.test/ep1.xml"])

        // 5d. CmsClient.resolvePlayableStream: T4 HTTP spider + JSON parse endpoint
        let mockSession = makeMockSession(manualRedirects: false)
        let cmsClient = CmsClient(session: mockSession)

        // T4 spider (`CmsClient.appendQuery` sorts params alphabetically: flag before play)
        let t4PlayUrl = "https://t4.source.test/vod?flag=main&play=vid_001"
        SourceDanmakuStubRouter.shared.register(
            urlString: t4PlayUrl,
            status: 200,
            body: Data(#"{"url":"https://cdn.t4.test/live.m3u8","parse":0,"danmaku":"https://dm.t4.test/vid_001.xml"}"#.utf8)
        )
        let t4Site = CmsSite(key: "t4_test", name: "T4测试源", type: 4, api: "https://t4.source.test/vod")
        let t4Playback = try await cmsClient.resolvePlayableStream(
            site: t4Site,
            lineName: "main",
            episode: CmsEpisode(name: "第1集", url: "vid_001")
        )
        XCTAssertEqual(t4Playback.originalUrl, "https://cdn.t4.test/live.m3u8")
        XCTAssertEqual(t4Playback.danmakuUrls, ["https://dm.t4.test/vid_001.xml"])

        // JSON parse endpoint (parses[] type 1) returning stream + danmaku
        let rawOfficialUrl = "https://official.video.test/play/ep1.html"
        let jsonParseEndpoint = "https://jx.parse.test/json?url=https%3A%2F%2Fofficial.video.test%2Fplay%2Fep1.html"
        SourceDanmakuStubRouter.shared.register(
            urlString: jsonParseEndpoint,
            status: 200,
            body: Data(#"{"code":200,"url":"https://cdn.jx.test/ep1.m3u8","danmu_url":"https://dm.jx.test/ep1.json"}"#.utf8)
        )
        let parseSite = CmsSite(key: "jx_site", name: "解析源", type: 1, api: "https://cms.jx.test/api.php")
        let parsePlayback = try await cmsClient.resolvePlayableStream(
            site: parseSite,
            lineName: "qq",
            episode: CmsEpisode(name: "第1集", url: rawOfficialUrl),
            parses: [CmsParse(name: "主解析", url: "https://jx.parse.test/json?url=", type: 1, flags: ["qq"])]
        )
        XCTAssertEqual(parsePlayback.originalUrl, "https://cdn.jx.test/ep1.m3u8")
        XCTAssertEqual(parsePlayback.danmakuUrls, ["https://dm.jx.test/ep1.json"])
    }
}
