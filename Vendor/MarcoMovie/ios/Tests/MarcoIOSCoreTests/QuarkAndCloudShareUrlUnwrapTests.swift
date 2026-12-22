// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only

import Foundation
import XCTest
@testable import MarcoIOSCore

// MARK: - Deterministic URLProtocol & Runtime Transport Mocks

private final class V14QuarkApiMockProtocol: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest, Data) -> (statusCode: Int, headers: [String: String], body: Data)

    private static let lock = NSLock()
    private static var activeHandler: Handler?

    static func install(handler: @escaping Handler) {
        lock.lock()
        activeHandler = handler
        lock.unlock()
    }

    static func reset() {
        lock.lock()
        activeHandler = nil
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    private static func readBody(from request: URLRequest) -> Data {
        if let body = request.httpBody {
            return body
        }
        guard let stream = request.httpBodyStream else {
            return Data()
        }
        stream.open()
        defer { stream.close() }
        var out = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count > 0 {
                out.append(buffer, count: count)
            } else {
                break
            }
        }
        return out
    }

    override func startLoading() {
        Self.lock.lock()
        let handler = Self.activeHandler
        Self.lock.unlock()

        guard let handler = handler, let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }

        let bodyData = Self.readBody(from: request)
        let reply = handler(request, bodyData)
        guard let response = HTTPURLResponse(
            url: url,
            statusCode: reply.statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: reply.headers
        ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }

        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if !reply.body.isEmpty {
            client?.urlProtocol(self, didLoad: reply.body)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private final class V14MockPythonTransport: PythonNativeBridgeTransport, @unchecked Sendable {
    typealias PlayHandler = @Sendable (_ method: String, _ argumentsJSON: String) throws -> String

    private let lock = NSLock()
    private var playCallCount = 0
    private var handler: PlayHandler

    init(handler: @escaping PlayHandler) {
        self.handler = handler
    }

    func setHandler(_ newHandler: @escaping PlayHandler) {
        lock.lock()
        handler = newHandler
        lock.unlock()
    }

    func resetCount() {
        lock.lock()
        playCallCount = 0
        lock.unlock()
    }

    func snapshotPlayCallCount() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return playCallCount
    }

    var isAvailable: Bool { true }

    func capabilities() -> PythonRuntimeStatus {
        PythonRuntimeStatus(ready: true, backend: "mock-v14", version: "3.12.0", maxSessions: 4)
    }

    func openSession(
        sessionId: String,
        package: PythonPackageDescriptor,
        proxyBaseURL: String?
    ) async throws {}

    func callSession(
        sessionId: String,
        callId: String,
        method: String,
        argumentsJSON: String,
        timeoutMs: Int
    ) async throws -> String {
        lock.lock()
        if method == "play" {
            playCallCount += 1
        }
        let active = handler
        lock.unlock()
        return try active(method, argumentsJSON)
    }

    func cancelCall(sessionId: String, callId: String) {}
    func closeSession(sessionId: String) async {}
}

private final class V14CountingFailingCatpawTransport: CatpawNativeBridgeTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var startCallCount = 0

    func snapshotStartCalls() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return startCallCount
    }

    var isAvailable: Bool { false }

    func start(root: String, script: String, ready: String) throws {
        lock.lock()
        startCallCount += 1
        lock.unlock()
        throw MarcoError.unsupported("Mock CatPaw transport unavailable")
    }

    func status() -> (started: Bool, exited: Bool) {
        (false, false)
    }
}

private final class V14QuarkFlowState: @unchecked Sendable {
    private let lock = NSLock()
    var saveAttemptCount = 0
    var deletedFidLists: [[String]] = []
    var playEndpointCalls = 0
    var forcePersistentQuotaFailure = false
    var forceMember401 = false

    func nextSaveAttempt() -> Int {
        lock.lock()
        defer { lock.unlock() }
        saveAttemptCount += 1
        return saveAttemptCount
    }

    func recordDeleted(_ fids: [String]) {
        lock.lock()
        deletedFidLists.append(fids)
        lock.unlock()
    }

    func recordPlayCall() {
        lock.lock()
        playEndpointCalls += 1
        lock.unlock()
    }

    func snapshot() -> (saveAttempts: Int, deletedLists: [[String]], playCalls: Int) {
        lock.lock()
        defer { lock.unlock() }
        return (saveAttemptCount, deletedFidLists, playEndpointCalls)
    }
}

private final class Quark412TestBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: Value

    init(_ initial: Value) {
        self.storage = initial
    }

    var value: Value {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    @discardableResult
    func withLock<R>(_ body: (inout Value) -> R) -> R {
        lock.lock()
        defer { lock.unlock() }
        return body(&storage)
    }
}

// MARK: - Tests

final class QuarkAndCloudShareUrlUnwrapTests: XCTestCase {
    private static func jsonReply(_ obj: Any, statusCode: Int = 200) -> (statusCode: Int, headers: [String: String], body: Data) {
        let data = (try? JSONSerialization.data(withJSONObject: obj)) ?? Data("{}".utf8)
        return (statusCode, ["Content-Type": "application/json; charset=utf-8"], data)
    }

    private func makeMockSession() -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [V14QuarkApiMockProtocol.self]
        cfg.httpShouldSetCookies = false
        return URLSession(configuration: cfg)
    }

    private func makeTempStorage() throws -> (storage: IOSStorageManager, dir: URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MarcoV14NetdiskTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let storage = IOSStorageManager(storageDirectory: dir, keychain: InMemoryKeychainStore())
        return (storage, dir)
    }

    private func installQuarkMockFlow(state: V14QuarkFlowState) {
        V14QuarkApiMockProtocol.install { request, bodyData in
            let url = request.url!
            let path = url.path
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let qMap = Dictionary(
                uniqueKeysWithValues: (comps?.queryItems ?? []).map { ($0.name, $0.value ?? "") }
            )

            if path == "/1/clouddrive/member" {
                if state.forceMember401 {
                    return Self.jsonReply(["status": 401, "code": 31001, "message": "未登录"], statusCode: 401)
                }
                return Self.jsonReply([
                    "status": 200,
                    "code": 0,
                    "data": ["member_type": "SVIP", "total_capacity": 6_000_000_000_000],
                ])
            }

            if path == "/1/clouddrive/share/sharepage/token" {
                return Self.jsonReply([
                    "status": 200,
                    "code": 0,
                    "data": ["stoken": "mock_stoken_v14"],
                ])
            }

            if path == "/1/clouddrive/share/sharepage/detail" {
                return Self.jsonReply([
                    "status": 200,
                    "code": 0,
                    "data": [
                        "share": ["title": "Dune 4K Collection", "status": 1],
                        "list": [
                            [
                                "fid": "sf_video_1",
                                "file_name": "Dune.Part.Two.2160p.HEVC.mkv",
                                "dir": false,
                                "file_type": 1,
                                "category": 1,
                                "size": 21_474_836_480,
                                "share_fid_token": "tok_video_1",
                                "sha1": "aaa111",
                            ],
                            [
                                "fid": "sf_sub_1",
                                "file_name": "Dune.Part.Two.2160p.HEVC.chs.srt",
                                "dir": false,
                                "file_type": 1,
                                "category": 4,
                                "size": 81_920,
                                "share_fid_token": "tok_sub_1",
                                "sha1": "bbb222",
                            ],
                        ],
                    ],
                    "metadata": ["_total": 2],
                ])
            }

            if path == "/1/clouddrive/file/sort" {
                let pdir = qMap["pdir_fid"] ?? "0"
                if pdir == "0" {
                    return Self.jsonReply([
                        "status": 200,
                        "code": 0,
                        "data": [
                            "list": [
                                [
                                    "fid": "temp_dir_01",
                                    "pdir_fid": "0",
                                    "file_name": "0000temp",
                                    "dir": true,
                                    "file_type": 0,
                                ],
                                [
                                    "fid": "root_precious_1",
                                    "pdir_fid": "0",
                                    "file_name": "Family_Archive.mkv",
                                    "dir": false,
                                    "file_type": 1,
                                ],
                            ],
                        ],
                        "metadata": ["_total": 2],
                    ])
                }
                if pdir == "temp_dir_01" {
                    if state.forcePersistentQuotaFailure {
                        return Self.jsonReply([
                            "status": 200,
                            "code": 0,
                            "data": ["list": [] as [[String: Any]]],
                            "metadata": ["_total": 0],
                        ])
                    }
                    return Self.jsonReply([
                        "status": 200,
                        "code": 0,
                        "data": [
                            "list": [
                                ["fid": "old_1", "pdir_fid": "temp_dir_01", "file_name": "old1.mkv", "dir": false],
                                ["fid": "old_2", "pdir_fid": "temp_dir_01", "file_name": "old2.mkv", "dir": false],
                                ["fid": "old_3", "pdir_fid": "temp_dir_01", "file_name": "old3.mkv", "dir": false],
                                ["fid": "old_4", "pdir_fid": "temp_dir_01", "file_name": "old4.mkv", "dir": false],
                                // Guard check: anomalous item outside tempDirFid MUST NEVER be deleted
                                ["fid": "root_leak_guard", "pdir_fid": "0", "file_name": "outside.mkv", "dir": false],
                            ],
                        ],
                        "metadata": ["_total": 5],
                    ])
                }
            }

            if path == "/1/clouddrive/file/delete" {
                if let bodyObj = (try? JSONSerialization.jsonObject(with: bodyData)) as? [String: Any],
                   let list = bodyObj["filelist"] as? [String]
                {
                    state.recordDeleted(list)
                }
                return Self.jsonReply(["status": 200, "code": 0, "data": ["task_id": "del_task_1"]])
            }

            if path == "/1/clouddrive/share/sharepage/save" {
                let attempt = state.nextSaveAttempt()
                if state.forcePersistentQuotaFailure || attempt == 1 {
                    return Self.jsonReply(
                        ["status": 400, "code": 31003, "message": "容量不足，请清理空间"],
                        statusCode: 400
                    )
                }
                return Self.jsonReply([
                    "status": 200,
                    "code": 0,
                    "data": [
                        "task_id": "save_task_1",
                        "save_as": ["save_as_top_fids": ["saved_owned_fid_1"]],
                    ],
                ])
            }

            if path == "/1/clouddrive/file/download" {
                return Self.jsonReply([
                    "status": 200,
                    "code": 0,
                    "data": [
                        [
                            "fid": "saved_owned_fid_1",
                            "download_url": "https://dl-pc.marco.test/download/opaque_stream?sign=v14ok",
                        ],
                    ],
                ])
            }

            if path == "/1/clouddrive/file/v2/play" {
                state.recordPlayCall()
                return Self.jsonReply([
                    "status": 200,
                    "code": 0,
                    "data": [
                        "video_list": [
                            [
                                "resolution": "4k",
                                "available": true,
                                "video_info": [
                                    "available": true,
                                    "height": 2160,
                                    "url": "https://stream.marco.test/hls/transcode_4k.m3u8?token=v14",
                                ],
                            ],
                        ],
                    ],
                ])
            }

            return Self.jsonReply(["status": 404, "code": 404, "message": "unhandled mock path \(path)"], statusCode: 404)
        }
    }

    // MARK: 1. Recursive Custom-Scheme & Percent-Decoded Share Unwrapping

    func testQuarkAndAliShareUrlRecursiveUnwrapAndCrossDriveRejection() throws {
        let rawQuarkShare = "https://pan.quark.cn/s/abc123def456?pwd=1234#/list/share/dir001"
        let encodedQuarkShare = "https%3A%2F%2Fpan.quark.cn%2Fs%2Fabc123def456%3Fpwd%3D1234"

        let plain = try XCTUnwrap(QuarkDriveClient.parseShareUrl(rawQuarkShare))
        XCTAssertEqual(plain.pwdId, "abc123def456")
        XCTAssertEqual(plain.passcode, "1234")
        XCTAssertEqual(plain.initialPdirFid, "dir001")

        let fromWogg = try XCTUnwrap(QuarkDriveClient.parseShareUrl("mmwogg://quark?share=\(encodedQuarkShare)&fid=fid99&parent=pdir88"))
        XCTAssertEqual(fromWogg.pwdId, "abc123def456")
        XCTAssertEqual(fromWogg.passcode, "1234")
        XCTAssertEqual(fromWogg.fid, "fid99")
        XCTAssertEqual(fromWogg.initialPdirFid, "pdir88")

        let fromCloud = try XCTUnwrap(QuarkDriveClient.parseShareUrl("mmcloud://quark?share=\(encodedQuarkShare)&fid=fid77&pdir_fid=pdir66"))
        XCTAssertEqual(fromCloud.pwdId, "abc123def456")
        XCTAssertEqual(fromCloud.fid, "fid77")
        XCTAssertEqual(fromCloud.initialPdirFid, "pdir66")

        let fromMmQuark = try XCTUnwrap(QuarkDriveClient.parseShareUrl("mmquark://share/abc123def456?pwd=1234&fid=fid55&pdir_fid=pdir44"))
        XCTAssertEqual(fromMmQuark.pwdId, "abc123def456")
        XCTAssertEqual(fromMmQuark.passcode, "1234")
        XCTAssertEqual(fromMmQuark.fid, "fid55")
        XCTAssertEqual(fromMmQuark.initialPdirFid, "pdir44")

        let fromMmShareEncoded = try XCTUnwrap(QuarkDriveClient.parseShareUrl("mmshare://\(encodedQuarkShare)"))
        XCTAssertEqual(fromMmShareEncoded.pwdId, "abc123def456")
        XCTAssertEqual(fromMmShareEncoded.passcode, "1234")

        let fromPush = try XCTUnwrap(QuarkDriveClient.parseShareUrl("push://https://pan.quark.cn/s/abc123def456?pwd=1234"))
        XCTAssertEqual(fromPush.pwdId, "abc123def456")
        XCTAssertEqual(fromPush.passcode, "1234")

        let fromNested = try XCTUnwrap(QuarkDriveClient.parseShareUrl("mmshare://mmwogg://quark?share=\(encodedQuarkShare)&fid=nestedFid"))
        XCTAssertEqual(fromNested.pwdId, "abc123def456")
        XCTAssertEqual(fromNested.fid, "nestedFid")

        // Cross-drive URIs must be rejected by QuarkDriveClient
        XCTAssertNil(QuarkDriveClient.parseShareUrl("mmcloud://ali?share=https%3A%2F%2Fwww.alipan.com%2Fs%2FaliShare001"))
        XCTAssertNil(QuarkDriveClient.parseShareUrl("mmwogg://uc?share=https%3A%2F%2Fdrive.uc.cn%2Fs%2FucShare001"))

        // AliShareClient recursive unwrapping
        let encodedAliShare = "https%3A%2F%2Fwww.alipan.com%2Fs%2FaliShare001%2Ffolder%2Ffld001%3Fpwd%3Dabcd"
        let aliWogg = try XCTUnwrap(AliShareClient.parseShareUrl("mmwogg://ali?share=\(encodedAliShare)&fid=aliFile1&parent=fld002"))
        XCTAssertEqual(aliWogg.shareId, "aliShare001")
        XCTAssertEqual(aliWogg.passcode, "abcd")
        XCTAssertEqual(aliWogg.fid, "aliFile1")
        XCTAssertEqual(aliWogg.initialFolderId, "fld002")

        let aliCloud = try XCTUnwrap(AliShareClient.parseShareUrl("mmcloud://ali?share=\(encodedAliShare)&file_id=aliFile2"))
        XCTAssertEqual(aliCloud.shareId, "aliShare001")
        XCTAssertEqual(aliCloud.fid, "aliFile2")

        let aliMmShare = try XCTUnwrap(AliShareClient.parseShareUrl("mmshare://\(encodedAliShare)"))
        XCTAssertEqual(aliMmShare.shareId, "aliShare001")
        XCTAssertEqual(aliMmShare.initialFolderId, "fld001")

        let aliPush = try XCTUnwrap(AliShareClient.parseShareUrl("push://https://www.aliyundrive.com/s/aliShare001?pwd=abcd"))
        XCTAssertEqual(aliPush.shareId, "aliShare001")
        XCTAssertEqual(aliPush.passcode, "abcd")

        // Cross-drive URIs must be rejected by AliShareClient
        XCTAssertNil(AliShareClient.parseShareUrl("mmquark://share/abc123def456?pwd=1234"))
        XCTAssertNil(AliShareClient.parseShareUrl("mmcloud://quark?share=\(encodedQuarkShare)"))
        XCTAssertFalse(AliShareClient.supportsEpisode("mmquark://share/abc123def456"))
        XCTAssertTrue(AliShareClient.supportsEpisode("mmwogg://ali?share=\(encodedAliShare)&fid=aliFile1"))

        // CloudShareUrlNormalizer percent-decoding & mmquark:// unwrapping
        let normMmShare = try CloudShareUrlNormalizer.normalizeCloudShareUrl("mmshare://\(encodedQuarkShare)")
        XCTAssertEqual(normMmShare, "https://pan.quark.cn/s/abc123def456?pwd=1234")

        let normMmQuark = try CloudShareUrlNormalizer.normalizeCloudShareUrl("mmquark://share/abc123def456?pwd=1234")
        XCTAssertEqual(normMmQuark, "https://pan.quark.cn/s/abc123def456?pwd=1234")
    }

    func testCloudShareUrlNormalizerCustomWrappersAndAliSupportsEpisode() throws {
        let encodedQuarkShare = "https%3A%2F%2Fpan.quark.cn%2Fs%2Fabc123def456%3Fpwd%3D1234"
        let doubleEncodedQuarkShare = "https%253A%252F%252Fpan.quark.cn%252Fs%252Fabc123def456%253Fpwd%253D1234"
        let encodedAliShare = "https%3A%2F%2Fwww.alipan.com%2Fs%2FaliShare001%2Ffolder%2Ffld001%3Fpwd%3Dabcd"
        let doubleEncodedAliShare = "https%253A%252F%252Fwww.alipan.com%252Fs%252FaliShare001%252Ffolder%252Ffld001%253Fpwd%253Dabcd"

        // 1. Direct mmwogg:// and mmcloud:// unwrapping (share=, url=, link=, single & double percent-encoding)
        XCTAssertEqual(
            try CloudShareUrlNormalizer.normalizeCloudShareUrl("mmwogg://quark?share=\(encodedQuarkShare)&fid=fid99"),
            "https://pan.quark.cn/s/abc123def456?pwd=1234"
        )
        XCTAssertEqual(
            try CloudShareUrlNormalizer.normalizeCloudShareUrl("mmwogg://quark?share=\(doubleEncodedQuarkShare)&fid=fid99"),
            "https://pan.quark.cn/s/abc123def456?pwd=1234"
        )
        XCTAssertEqual(
            try CloudShareUrlNormalizer.normalizeCloudShareUrl("mmwogg://quark?link=\(encodedQuarkShare)"),
            "https://pan.quark.cn/s/abc123def456?pwd=1234"
        )
        XCTAssertEqual(
            try CloudShareUrlNormalizer.normalizeCloudShareUrl("mmcloud://ali?share=\(encodedAliShare)&file_id=aliFile2"),
            "https://www.alipan.com/s/aliShare001/folder/fld001?pwd=abcd"
        )
        XCTAssertEqual(
            try CloudShareUrlNormalizer.normalizeCloudShareUrl("mmcloud://ali?url=\(doubleEncodedAliShare)"),
            "https://www.alipan.com/s/aliShare001/folder/fld001?pwd=abcd"
        )
        XCTAssertEqual(
            try CloudShareUrlNormalizer.normalizeCloudShareUrl("mmcloud://ali?link=\(encodedAliShare)"),
            "https://www.alipan.com/s/aliShare001/folder/fld001?pwd=abcd"
        )

        // 2. Percent-encoded outer mmwogg:// & mmcloud:// wrappers
        XCTAssertEqual(
            try CloudShareUrlNormalizer.normalizeCloudShareUrl("mmwogg%3A%2F%2Fquark%3Fshare%3D\(doubleEncodedQuarkShare)%26fid%3D99"),
            "https://pan.quark.cn/s/abc123def456?pwd=1234"
        )
        XCTAssertEqual(
            try CloudShareUrlNormalizer.normalizeCloudShareUrl("mmcloud%3A%2F%2Fali%3Fshare%3D\(doubleEncodedAliShare)"),
            "https://www.alipan.com/s/aliShare001/folder/fld001?pwd=abcd"
        )

        // 3. mmquark://, mmshare://, and push:// (raw, encoded, query-wrapped, and nested up to depth 6)
        XCTAssertEqual(
            try CloudShareUrlNormalizer.normalizeCloudShareUrl("mmquark://share/abc123def456?pwd=1234"),
            "https://pan.quark.cn/s/abc123def456?pwd=1234"
        )
        XCTAssertEqual(
            try CloudShareUrlNormalizer.normalizeCloudShareUrl("mmquark://?link=\(encodedQuarkShare)"),
            "https://pan.quark.cn/s/abc123def456?pwd=1234"
        )
        XCTAssertEqual(
            try CloudShareUrlNormalizer.normalizeCloudShareUrl("mmshare://open?link=\(encodedAliShare)"),
            "https://www.alipan.com/s/aliShare001/folder/fld001?pwd=abcd"
        )
        XCTAssertEqual(
            try CloudShareUrlNormalizer.normalizeCloudShareUrl("push://\(encodedAliShare)"),
            "https://www.alipan.com/s/aliShare001/folder/fld001?pwd=abcd"
        )
        XCTAssertEqual(
            try CloudShareUrlNormalizer.normalizeCloudShareUrl("push://mmshare://mmwogg://quark?share=\(encodedQuarkShare)&fid=nested"),
            "https://pan.quark.cn/s/abc123def456?pwd=1234"
        )

        // Recursive depth cap: 6 layers succeed, 7+ layers safely return nil
        let sixLayers = String(repeating: "mmshare://", count: 6) + "https://pan.quark.cn/s/abc123def456?pwd=1234"
        let sevenLayers = String(repeating: "mmshare://", count: 7) + "https://pan.quark.cn/s/abc123def456?pwd=1234"
        XCTAssertEqual(
            try CloudShareUrlNormalizer.normalizeCloudShareUrl(sixLayers),
            "https://pan.quark.cn/s/abc123def456?pwd=1234"
        )
        XCTAssertNil(try CloudShareUrlNormalizer.normalizeCloudShareUrl(sevenLayers))

        // strictClipboard remains strict and does not unwrap custom-scheme wrappers
        XCTAssertNil(
            try CloudShareUrlNormalizer.normalizeCloudShareUrl(
                "mmwogg://quark?share=\(encodedQuarkShare)",
                strictClipboard: true
            )
        )

        // 4. AliShareClient.supportsEpisode returns true for mmshare:// & push:// wrapped Ali links, false for Quark/115
        XCTAssertTrue(AliShareClient.supportsEpisode("mmshare://https://www.alipan.com/s/aliShare001"))
        XCTAssertTrue(AliShareClient.supportsEpisode("mmshare://\(encodedAliShare)"))
        XCTAssertTrue(AliShareClient.supportsEpisode("mmshare://open?share=\(encodedAliShare)&fid=aliFile1"))
        XCTAssertTrue(AliShareClient.supportsEpisode("mmshare://open?link=\(encodedAliShare)"))
        XCTAssertTrue(AliShareClient.supportsEpisode("push://https://www.aliyundrive.com/s/aliShare001?pwd=abcd"))
        XCTAssertTrue(AliShareClient.supportsEpisode("push://\(encodedAliShare)"))
        XCTAssertTrue(AliShareClient.supportsEpisode("mmwogg://ali?share=\(encodedAliShare)&fid=aliFile1"))
        XCTAssertTrue(AliShareClient.supportsEpisode("mmcloud://ali?share=\(encodedAliShare)&file_id=aliFile2"))

        var comps115 = URLComponents()
        comps115.scheme = "https"
        comps115.host = "115.com"
        comps115.path = "/s/sw115share01"
        comps115.queryItems = [URLQueryItem(name: "password", value: "ab12")]
        let raw115Share = try XCTUnwrap(comps115.string)
        let encoded115Share = try XCTUnwrap(raw115Share.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed))

        XCTAssertFalse(AliShareClient.supportsEpisode("mmshare://https://pan.quark.cn/s/abc123def456?pwd=1234"))
        XCTAssertFalse(AliShareClient.supportsEpisode("mmshare://\(encodedQuarkShare)"))
        XCTAssertFalse(AliShareClient.supportsEpisode("push://https://pan.quark.cn/s/abc123def456?pwd=1234"))
        XCTAssertFalse(AliShareClient.supportsEpisode("mmquark://share/abc123def456"))
        XCTAssertFalse(AliShareClient.supportsEpisode("mmcloud://quark?share=\(encodedQuarkShare)"))
        XCTAssertFalse(AliShareClient.supportsEpisode("mmshare://\(raw115Share)"))
        XCTAssertFalse(AliShareClient.supportsEpisode("push://\(raw115Share)"))
        XCTAssertFalse(AliShareClient.supportsEpisode("mm115://share/sw115share01"))
        XCTAssertFalse(AliShareClient.supportsEpisode("mmcloud://115?share=\(encoded115Share)"))
    }

    // MARK: 2. Quark 0000temp Quota-Full Auto-Cleanup & Retry

    func testQuarkQuotaFullAutoCleansOnlyOldestTempFilesAndRetriesSave() async throws {
        let state = V14QuarkFlowState()
        installQuarkMockFlow(state: state)
        defer { V14QuarkApiMockProtocol.reset() }

        let session = makeMockSession()
        defer { session.invalidateAndCancel() }
        let client = QuarkDriveClient(session: session)

        let playback = try await client.resolvePlayback(
            shareUrl: "https://pan.quark.cn/s/abc123def456?pwd=1234",
            fid: "sf_video_1",
            cookie: "__pus=valid_pus_token; __puus=valid_puus_token",
            preferredQuality: "auto"
        )

        XCTAssertEqual(playback.playableUrl.absoluteString, "https://dl-pc.marco.test/download/opaque_stream?sign=v14ok")
        XCTAssertEqual(playback.containerHint, "mkv")
        XCTAssertEqual(playback.subtitleUrls.count, 1)

        let snap = state.snapshot()
        XCTAssertEqual(snap.saveAttempts, 2, "Expected initial quota-full save + 1 automatic retry after cleanup")
        XCTAssertEqual(snap.deletedLists.count, 1, "Expected exactly one cleanup batch inside 0000temp")
        XCTAssertEqual(snap.deletedLists.first, ["old_1", "old_2"], "Must delete ONLY oldest half strictly inside 0000temp")
        let allDeleted = snap.deletedLists.flatMap { $0 }
        XCTAssertFalse(allDeleted.contains("temp_dir_01"))
        XCTAssertFalse(allDeleted.contains("root_precious_1"))
        XCTAssertFalse(allDeleted.contains("root_leak_guard"))
    }

    // MARK: 3. Quark Share Transcode Fallback When Quota Persists

    func testQuarkShareTranscodeFallbackWhenQuotaPersists() async throws {
        let state = V14QuarkFlowState()
        state.forcePersistentQuotaFailure = true
        installQuarkMockFlow(state: state)
        defer { V14QuarkApiMockProtocol.reset() }

        let session = makeMockSession()
        defer { session.invalidateAndCancel() }
        let client = QuarkDriveClient(session: session)

        let playback = try await client.resolvePlayback(
            shareUrl: "https://pan.quark.cn/s/abc123def456?pwd=1234",
            fid: "sf_video_1",
            cookie: "__pus=valid_pus_token; __puus=valid_puus_token",
            preferredQuality: "auto"
        )

        XCTAssertEqual(playback.playableUrl.absoluteString, "https://stream.marco.test/hls/transcode_4k.m3u8?token=v14")
        XCTAssertEqual(playback.containerHint, "m3u8")
        XCTAssertEqual(playback.kernelLabel, "夸克转码")
        XCTAssertGreaterThanOrEqual(state.snapshot().playCalls, 1)
    }

    // MARK: 4. Typed Netdisk Auth Errors, HTTP 401 Session Expiry & Loopback Guard

    func testTypedNetdiskAuthErrorsQuark401AndLoopbackDriveDetection() async throws {
        // 4A. Typed MarcoError cases + marcoNetdiskAuthIssue
        let requiredErr = MarcoError.netdiskAuthRequired(driveKey: "ali", message: "请先登录阿里云盘")
        XCTAssertEqual(requiredErr.errorDescription, "请先登录阿里云盘")
        let reqIssue = try XCTUnwrap((requiredErr as Error).marcoNetdiskAuthIssue)
        XCTAssertEqual(reqIssue.driveKey, "ali")
        XCTAssertFalse(reqIssue.isExpired)
        XCTAssertEqual(reqIssue.message, "请先登录阿里云盘")

        let expiredErr = MarcoError.netdiskSessionExpired(driveKey: "baidu", message: "百度网盘授权已过期")
        let expIssue = try XCTUnwrap((expiredErr as Error).marcoNetdiskAuthIssue)
        XCTAssertEqual(expIssue.driveKey, "baidu")
        XCTAssertTrue(expIssue.isExpired)

        // Legacy fallback string inference
        let legacyRequired: Error = MarcoError.unsupportedSite("请先在「设置 -> 4K 网盘账号」登录我的夸父（夸克网盘）")
        let legacyReqIssue = try XCTUnwrap(legacyRequired.marcoNetdiskAuthIssue)
        XCTAssertEqual(legacyReqIssue.driveKey, "quark")
        XCTAssertFalse(legacyReqIssue.isExpired)

        let legacyExpired: Error = MarcoError.networkFailure("阿里云盘登录已失效，请重新扫码")
        let legacyExpIssue = try XCTUnwrap(legacyExpired.marcoNetdiskAuthIssue)
        XCTAssertEqual(legacyExpIssue.driveKey, "ali")
        XCTAssertTrue(legacyExpIssue.isExpired)

        // 4B. Quark HTTP 401 -> MarcoError.netdiskSessionExpired(driveKey: "quark", ...)
        let state = V14QuarkFlowState()
        state.forceMember401 = true
        installQuarkMockFlow(state: state)
        defer { V14QuarkApiMockProtocol.reset() }

        let session = makeMockSession()
        defer { session.invalidateAndCancel() }
        let client = QuarkDriveClient(session: session)

        do {
            _ = try await client.resolvePlayback(
                shareUrl: "https://pan.quark.cn/s/abc123def456",
                fid: "sf_video_1",
                cookie: "__pus=expired_pus; __puus=expired_puus"
            )
            XCTFail("Expected QuarkDriveClient to throw netdiskSessionExpired on HTTP 401")
        } catch let err as MarcoError {
            guard case .netdiskSessionExpired(let driveKey, _) = err else {
                return XCTFail("Expected .netdiskSessionExpired, got \(err)")
            }
            XCTAssertEqual(driveKey, "quark")
            let issue = try XCTUnwrap(err.netdiskAuthIssue)
            XCTAssertTrue(issue.isExpired)
            XCTAssertEqual(issue.driveKey, "quark")
        }

        // 4C. NetdiskShareResolver missing login throws typed netdiskAuthRequired; loopback is NEVER hijacked
        let (storage, dir) = try makeTempStorage()
        defer { try? FileManager.default.removeItem(at: dir) }
        let resolver = NetdiskShareResolver(session: session)
        do {
            _ = try await resolver.resolvePlayback(
                rawUrl: "https://pan.quark.cn/s/abc123def456",
                lineName: "夸克4K",
                storage: storage,
                rangeProxy: nil
            )
            XCTFail("Expected NetdiskShareResolver to throw netdiskAuthRequired when Quark cookie is missing")
        } catch let err as MarcoError {
            guard case .netdiskAuthRequired(let driveKey, _) = err else {
                return XCTFail("Expected .netdiskAuthRequired, got \(err)")
            }
            XCTAssertEqual(driveKey, "quark")
        }

        // Loopback spider local proxies MUST NEVER be detected as netdisk shares
        XCTAssertNil(NetdiskShareResolver.detectDriveKey(
            for: "http://127.0.0.1:9978/proxy?do=quark&url=https://pan.quark.cn/s/abc123",
            lineName: "夸克4K"
        ))
        XCTAssertNil(NetdiskShareResolver.detectDriveKey(
            for: "http://localhost:19978/proxy?do=ali",
            lineName: "阿里云盘"
        ))
        XCTAssertFalse(NetdiskShareResolver.isSharePageOrCustomScheme(
            "http://127.0.0.1:9978/proxy?do=quark&url=https://pan.quark.cn/s/abc123"
        ))
    }

    // MARK: 5. CmsClient Short-Circuit, Spider Fallback, Multi-Quality Array & Loopback Isolation

    func testCmsClientNetdiskShortCircuitSpiderFallbackMultiQualityAndLoopbackProtection() async throws {
        let state = V14QuarkFlowState()
        installQuarkMockFlow(state: state)
        defer { V14QuarkApiMockProtocol.reset() }

        let (storage, dir) = try makeTempStorage()
        defer { try? FileManager.default.removeItem(at: dir) }
        try storage.setNetdiskCredential("__pus=valid_pus_token; __puus=valid_puus_token", for: .quark)

        let session = makeMockSession()
        defer { session.invalidateAndCancel() }

        let pyTransport = V14MockPythonTransport { _, _ in
            #"{"url": "https://cdn.marco.test/fallback.mp4", "parse": 0}"#
        }
        let pythonHost = PythonSourceHost(transport: pyTransport)
        let catpawTransport = V14CountingFailingCatpawTransport()
        let catpawHost = CatpawSourceHost(
            transport: catpawTransport,
            rootDirectory: dir.appendingPathComponent("catpaw", isDirectory: true),
            session: session
        )
        let cmsClient = CmsClient(
            session: session,
            pythonHost: pythonHost,
            catpawHost: catpawHost
        )

        let pySite = CmsSite(
            key: "v14_py_netdisk",
            name: "V14 Python 网盘源",
            type: 3,
            api: "csp_LocalScript.py",
            ext: #"{"script":"class Spider:\n  pass"}"#
        )
        let bundleHash = String(repeating: "a", count: 64)
        let catpawSite = CmsSite(
            key: "v14_catpaw_netdisk",
            name: "V14 CatPaw 网盘源",
            type: 3,
            api: "catpaw://\(bundleHash)/spider/quark"
        )

        // 5A. Marco-native URI (`mmwogg://quark?...`) MUST short-circuit BEFORE Python / CatPaw /play
        let nativeEpisode = CmsEpisode(
            name: "第01集",
            url: "mmwogg://quark?share=https%3A%2F%2Fpan.quark.cn%2Fs%2Fabc123def456%3Fpwd%3D1234&fid=sf_video_1",
            originalFileName: "Dune.Part.Two.2160p.HEVC.mkv",
            containerHint: "mkv"
        )
        let fromPyShortCircuit = try await cmsClient.resolvePlayableStream(
            site: pySite,
            lineName: "夸克原画",
            episode: nativeEpisode,
            storage: storage
        )
        XCTAssertEqual(fromPyShortCircuit.playableUrl.absoluteString, "https://dl-pc.marco.test/download/opaque_stream?sign=v14ok")
        XCTAssertEqual(fromPyShortCircuit.containerHint, "mkv")
        XCTAssertEqual(pyTransport.snapshotPlayCallCount(), 0, "Marco-native URI must bypass Python /play")

        let fromCatpawShortCircuit = try await cmsClient.resolvePlayableStream(
            site: catpawSite,
            lineName: "夸克原画",
            episode: nativeEpisode,
            storage: storage
        )
        XCTAssertEqual(fromCatpawShortCircuit.playableUrl.absoluteString, "https://dl-pc.marco.test/download/opaque_stream?sign=v14ok")
        XCTAssertEqual(catpawTransport.snapshotStartCalls(), 0, "Marco-native URI must bypass CatPaw /play")

        // 5B. Python /play throwing an error on a Quark share URL MUST automatically fall back to native NetdiskShareResolver
        pyTransport.setHandler { _, _ in
            throw MarcoError.scriptExecutionFailed("mock python spider crashed during /play")
        }
        let shareEpisode = CmsEpisode(
            name: "Dune.Part.Two.2160p.HEVC.mkv",
            url: "https://pan.quark.cn/s/abc123def456?pwd=1234"
        )
        let fromPyErrorFallback = try await cmsClient.resolvePlayableStream(
            site: pySite,
            lineName: "夸克4K",
            episode: shareEpisode,
            storage: storage
        )
        XCTAssertEqual(fromPyErrorFallback.playableUrl.absoluteString, "https://dl-pc.marco.test/download/opaque_stream?sign=v14ok")
        XCTAssertEqual(pyTransport.snapshotPlayCallCount(), 1)

        // 5C. Python /play returning an unexpanded share page MUST fall back to native NetdiskShareResolver
        pyTransport.setHandler { _, _ in
            #"{"url": "https://pan.quark.cn/s/abc123def456?pwd=1234", "parse": 0}"#
        }
        let fromPyShareReturn = try await cmsClient.resolvePlayableStream(
            site: pySite,
            lineName: "夸克4K",
            episode: shareEpisode,
            storage: storage
        )
        XCTAssertEqual(fromPyShareReturn.playableUrl.absoluteString, "https://dl-pc.marco.test/download/opaque_stream?sign=v14ok")

        // 5D. CatPaw /play throwing (unavailable runtime) on a Quark share URL MUST fall back to native NetdiskShareResolver
        let fromCatpawFallback = try await cmsClient.resolvePlayableStream(
            site: catpawSite,
            lineName: "夸克4K",
            episode: shareEpisode,
            storage: storage
        )
        XCTAssertEqual(fromCatpawFallback.playableUrl.absoluteString, "https://dl-pc.marco.test/download/opaque_stream?sign=v14ok")

        // 5E. Python /play returning TVBox multi-quality array `url` MUST extract first valid playable URL
        pyTransport.setHandler { _, _ in
            #"{"url": ["原画4K", "https://cdn.marco.test/vod/ep01_4k.mp4", "标清", "https://cdn.marco.test/vod/ep01_sd.mp4"], "parse": 0}"#
        }
        let multiQualityEpisode = CmsEpisode(name: "第01集", url: "mmpy://play?flag=line1&id=vid_1001")
        let fromMultiQuality = try await cmsClient.resolvePlayableStream(
            site: pySite,
            lineName: "极速线路",
            episode: multiQualityEpisode,
            storage: storage
        )
        XCTAssertEqual(fromMultiQuality.playableUrl.absoluteString, "https://cdn.marco.test/vod/ep01_4k.mp4")

        // 5F. Python /play returning loopback local proxy MUST NOT be hijacked into NetdiskShareResolver
        pyTransport.setHandler { _, _ in
            #"{"url": "http://127.0.0.1:9978/proxy?do=quark&fid=sf_video_1", "parse": 0}"#
        }
        let loopbackEpisode = CmsEpisode(name: "第01集", url: "mmpy://play?flag=quark&id=vid_loopback")
        let fromLoopback = try await cmsClient.resolvePlayableStream(
            site: pySite,
            lineName: "夸克4K",
            episode: loopbackEpisode,
            storage: storage
        )
        XCTAssertEqual(fromLoopback.playableUrl.absoluteString, "http://127.0.0.1:9978/proxy?do=quark&fid=sf_video_1")

        // 5G. Static CmsClient helper contracts
        XCTAssertEqual(
            CmsClient.extractPlayUrl(from: [
                "url": ["空线路", "null", "原画", "https://cdn.marco.test/movie.mkv"],
            ]),
            "https://cdn.marco.test/movie.mkv"
        )
        XCTAssertTrue(CmsClient.isMarcoNativeNetdiskUri("mmwogg://quark?share=abc"))
        XCTAssertTrue(CmsClient.isMarcoNativeNetdiskUri("mmcloud://ali?fid=1"))
        XCTAssertTrue(CmsClient.isMarcoNativeNetdiskUri("push://https://pan.quark.cn/s/abc123"))
        XCTAssertFalse(CmsClient.isMarcoNativeNetdiskUri("push://https://cdn.marco.test/direct.m3u8"))
        XCTAssertTrue(CmsClient.isEmptyOrPlaceholderPlayUrl("error://failed"))
        XCTAssertTrue(CmsClient.isEmptyOrPlaceholderPlayUrl("null"))
        // Opaque spider IDs must NEVER trigger netdisk fallback even when lineName mentions a drive
        XCTAssertNil(CmsClient.resolveNetdiskFallbackTarget(
            returnedUrl: nil,
            originalUrl: "12345$$$67890",
            episodeUrl: "mmjs://play?flag=quark&id=12345$$$67890",
            lineName: "夸克4K"
        ))
        XCTAssertEqual(
            CmsClient.resolveNetdiskFallbackTarget(
                returnedUrl: "error",
                originalUrl: "https://pan.quark.cn/s/abc123def456",
                episodeUrl: "https://pan.quark.cn/s/abc123def456",
                lineName: "夸克4K"
            ),
            "https://pan.quark.cn/s/abc123def456"
        )

        await pythonHost.closeAll()
    }

    // MARK: 6. Quark HTTP 412 -> Strip __puus + Refresh with V3 UA + Propagate Header

    func testQuarkHttp412RefreshesPuusSwitchesToV3UaAndPropagatesHeader() async throws {
        let memberCookiesSeen = Quark412TestBox<[String]>([])
        let downloadCalls = Quark412TestBox<[(ua: String, cookie: String)]>([])
        let rotatedCookies = Quark412TestBox<[String]>([])

        V14QuarkApiMockProtocol.install { request, _ in
            let url = request.url!
            let path = url.path
            let ua = request.value(forHTTPHeaderField: "User-Agent") ?? ""
            let cookie = request.value(forHTTPHeaderField: "Cookie") ?? ""

            if path == "/1/clouddrive/member" {
                memberCookiesSeen.withLock { $0.append(cookie) }
                let payload = (try? JSONSerialization.data(withJSONObject: [
                    "status": 200,
                    "code": 0,
                    "data": ["member_type": "SVIP", "total_capacity": 6_000_000_000_000],
                ])) ?? Data("{}".utf8)
                var headers = ["Content-Type": "application/json; charset=utf-8"]
                if !cookie.contains("__puus=") {
                    headers["Set-Cookie"] = "__puus=fresh_puus_v3; Path=/; Domain=.quark.cn"
                }
                return (200, headers, payload)
            }
            if path == "/1/clouddrive/file/sort" {
                return Self.jsonReply([
                    "status": 200,
                    "code": 0,
                    "data": ["list": [["fid": "temp_dir_412", "file_name": "0000temp", "dir": true, "file_type": 0]]],
                ])
            }
            if path == "/1/clouddrive/share/sharepage/save" {
                return Self.jsonReply([
                    "status": 200,
                    "code": 0,
                    "data": ["save_as": ["save_as_top_fids": ["owned_fid_412"]]],
                ])
            }
            if path == "/1/clouddrive/file/download" {
                downloadCalls.withLock { $0.append((ua: ua, cookie: cookie)) }
                if !cookie.contains("__puus=fresh_puus_v3") || ua != QuarkDriveClient.electronUserAgentV3 {
                    return Self.jsonReply(["status": 412, "code": 412, "message": "Precondition Failed"], statusCode: 412)
                }
                return Self.jsonReply([
                    "status": 200,
                    "code": 0,
                    "data": [[
                        "fid": "owned_fid_412",
                        "download_url": "https://dl-pc.marco.test/download/after_412.mkv",
                    ]],
                ])
            }
            if path == "/1/clouddrive/file/v2/play" {
                return Self.jsonReply(["status": 200, "code": 0, "data": ["video_list": []]])
            }
            return Self.jsonReply(["status": 404, "code": 404], statusCode: 404)
        }
        defer { V14QuarkApiMockProtocol.reset() }

        let session = makeMockSession()
        defer { session.invalidateAndCancel() }
        let client = QuarkDriveClient(session: session)

        let fastUri = QuarkDriveClient.buildStablePlayUri(
            pwdId: "qk412share01",
            fid: "sf_vid_412",
            pdirFid: "0",
            passcode: "",
            stoken: "stoken_412",
            shareFidToken: "sft_412",
            fileName: "Movie.4K.mkv"
        )
        let playback = try await client.resolvePlayback(
            shareUrl: fastUri,
            fid: "sf_vid_412",
            cookie: "__pus=valid_pus_412; __puus=stale_puus_1",
            preferredQuality: "auto",
            onCookieRotated: { updated in
                rotatedCookies.withLock { $0.append(updated) }
            }
        )

        XCTAssertEqual(playback.playableUrl.absoluteString, "https://dl-pc.marco.test/download/after_412.mkv")
        XCTAssertEqual(playback.headers["User-Agent"], QuarkDriveClient.electronUserAgentV3)
        XCTAssertTrue((playback.headers["Cookie"] ?? "").contains("__puus=fresh_puus_v3"))
        XCTAssertTrue(rotatedCookies.value.contains(where: { $0.contains("__puus=fresh_puus_v3") }))
        XCTAssertEqual(downloadCalls.value.count, 2, "Expected initial 412 + 1 recovered retry")
        XCTAssertTrue(
            memberCookiesSeen.value.contains(where: { $0.contains("__pus=valid_pus_412") && !$0.contains("__puus=") }),
            "412 recovery must strip stale __puus while retaining __pus so Quark issues a fresh __puus"
        )
    }

    // MARK: 7. Quark CDN HTTP 412 -> Refresh + Re-fetch -> Degrade to fMP4 Over m3u8

    func testQuarkCdn412RefreshesPuusAndFallsBackToTranscodedFmp4WhenCdnStaysBlocked() async throws {
        let cdnProbeCount = Quark412TestBox<Int>(0)
        let downloadAttempts = Quark412TestBox<Int>(0)

        V14QuarkApiMockProtocol.install { request, _ in
            let url = request.url!
            let host = (url.host ?? "").lowercased()
            let path = url.path
            let cookie = request.value(forHTTPHeaderField: "Cookie") ?? ""

            if host == "drive.quark.cn" {
                cdnProbeCount.withLock { $0 += 1 }
                return (412, ["Content-Type": "text/plain"], Data("Precondition Failed".utf8))
            }
            if path == "/1/clouddrive/member" {
                let payload = (try? JSONSerialization.data(withJSONObject: [
                    "status": 200,
                    "code": 0,
                    "data": ["member_type": "SVIP", "total_capacity": 6_000_000_000_000],
                ])) ?? Data("{}".utf8)
                var headers = ["Content-Type": "application/json; charset=utf-8"]
                if !cookie.contains("__puus=") {
                    headers["Set-Cookie"] = "__puus=cdn_refreshed_puus; Path=/; Domain=.quark.cn"
                }
                return (200, headers, payload)
            }
            if path == "/1/clouddrive/file/sort" {
                return Self.jsonReply([
                    "status": 200,
                    "code": 0,
                    "data": ["list": [["fid": "temp_dir_cdn", "file_name": "0000temp", "dir": true, "file_type": 0]]],
                ])
            }
            if path == "/1/clouddrive/share/sharepage/save" {
                return Self.jsonReply([
                    "status": 200,
                    "code": 0,
                    "data": ["save_as": ["save_as_top_fids": ["owned_fid_cdn"]]],
                ])
            }
            if path == "/1/clouddrive/file/download" {
                let attempt = downloadAttempts.withLock { val -> Int in
                    val += 1
                    return val
                }
                let dlUrl = attempt == 1
                    ? "https://drive.quark.cn/download/blocked_orig_1.mkv"
                    : "https://drive.quark.cn/download/still_blocked_orig_2.mkv"
                return Self.jsonReply([
                    "status": 200,
                    "code": 0,
                    "data": [["fid": "owned_fid_cdn", "download_url": dlUrl]],
                ])
            }
            if path == "/1/clouddrive/file/v2/play" {
                return Self.jsonReply([
                    "status": 200,
                    "code": 0,
                    "data": [
                        "video_list": [
                            [
                                "resolution": "4k",
                                "available": true,
                                "video_info": [
                                    "available": true,
                                    "height": 2160,
                                    "url": "https://stream.marco.test/hls/4k_variant.m3u8?token=hls",
                                ],
                            ],
                            [
                                "resolution": "4k",
                                "available": true,
                                "video_info": [
                                    "available": true,
                                    "height": 2160,
                                    "url": "https://stream.marco.test/fmp4/4k_variant.mp4?token=fmp4",
                                ],
                            ],
                        ],
                    ],
                ])
            }
            return Self.jsonReply(["status": 404, "code": 404], statusCode: 404)
        }
        defer { V14QuarkApiMockProtocol.reset() }

        let session = makeMockSession()
        defer { session.invalidateAndCancel() }
        let client = QuarkDriveClient(session: session)

        let fastUri = QuarkDriveClient.buildStablePlayUri(
            pwdId: "qkcdn412",
            fid: "sf_cdn_1",
            pdirFid: "0",
            passcode: "",
            stoken: "stoken_cdn",
            shareFidToken: "sft_cdn",
            fileName: "Blockbuster.4K.iso"
        )
        let playback = try await client.resolvePlayback(
            shareUrl: fastUri,
            fid: "sf_cdn_1",
            cookie: "__pus=valid_pus_cdn; __puus=old_puus_cdn",
            preferredQuality: "auto"
        )

        XCTAssertGreaterThanOrEqual(cdnProbeCount.value, 2, "Expected CDN 412 probe before and after __puus refresh")
        XCTAssertEqual(downloadAttempts.value, 2, "Expected /file/download re-fetch after CDN 412")
        XCTAssertEqual(playback.playableUrl.absoluteString, "https://stream.marco.test/fmp4/4k_variant.mp4?token=fmp4")
        XCTAssertEqual(playback.kernelLabel, "夸克转码")
        XCTAssertEqual(playback.containerHint, "mp4", "Transcoded fMP4 must never retain .iso containerHint")
        XCTAssertEqual(playback.headers["User-Agent"], QuarkDriveClient.electronUserAgentV3)
        XCTAssertTrue((playback.headers["Cookie"] ?? "").contains("__puus=cdn_refreshed_puus"))
    }

    // MARK: 8. Quark Download HTTP 404 / code 21001 -> Delay Retry + Re-Save Fresh Owned Fid

    func testQuarkDownload404And21001RetriesAndResavesFreshOwnedFid() async throws {
        let saveCounter = Quark412TestBox<Int>(0)
        let downloadFids = Quark412TestBox<[String]>([])

        V14QuarkApiMockProtocol.install { request, bodyData in
            let url = request.url!
            let path = url.path

            if path == "/1/clouddrive/member" {
                return Self.jsonReply(["status": 200, "code": 0, "data": ["member_type": "SVIP"]])
            }
            if path == "/1/clouddrive/share/sharepage/token" {
                return Self.jsonReply(["status": 200, "code": 0, "data": ["stoken": "fresh_stoken_404"]])
            }
            if path == "/1/clouddrive/share/sharepage/detail" {
                return Self.jsonReply([
                    "status": 200,
                    "code": 0,
                    "metadata": ["_total": 1],
                    "data": [
                        "share": ["title": "404 Test", "status": 1],
                        "list": [[
                            "fid": "sf_404_vid",
                            "file_name": "Episode.01.mkv",
                            "dir": false,
                            "file_type": 1,
                            "category": 1,
                            "size": 1_500_000_000,
                            "share_fid_token": "fresh_sft_404",
                        ]],
                    ],
                ])
            }
            if path == "/1/clouddrive/file/sort" {
                return Self.jsonReply([
                    "status": 200,
                    "code": 0,
                    "data": ["list": [["fid": "temp_dir_404", "file_name": "0000temp", "dir": true, "file_type": 0]]],
                ])
            }
            if path == "/1/clouddrive/share/sharepage/save" {
                let n = saveCounter.withLock { val -> Int in
                    val += 1
                    return val
                }
                let savedFid = (n == 1) ? "evicted_fid_1" : "resaved_fid_2"
                return Self.jsonReply([
                    "status": 200,
                    "code": 0,
                    "data": ["save_as": ["save_as_top_fids": [savedFid]]],
                ])
            }
            if path == "/1/clouddrive/file/download" {
                let bodyObj = (try? JSONSerialization.jsonObject(with: bodyData)) as? [String: Any]
                let fid = ((bodyObj?["fids"] as? [String])?.first) ?? ""
                downloadFids.withLock { $0.append(fid) }
                if fid == "evicted_fid_1" {
                    return Self.jsonReply(["status": 404, "code": 21001, "message": "file not exist"], statusCode: 404)
                }
                return Self.jsonReply([
                    "status": 200,
                    "code": 0,
                    "data": [[
                        "fid": "resaved_fid_2",
                        "download_url": "https://dl-pc.marco.test/download/resaved_ok.mkv",
                    ]],
                ])
            }
            if path == "/1/clouddrive/file/v2/play" {
                return Self.jsonReply(["status": 200, "code": 0, "data": ["video_list": []]])
            }
            return Self.jsonReply(["status": 404, "code": 404], statusCode: 404)
        }
        defer { V14QuarkApiMockProtocol.reset() }

        let session = makeMockSession()
        defer { session.invalidateAndCancel() }
        let client = QuarkDriveClient(session: session)

        let playback = try await client.resolvePlayback(
            shareUrl: "https://pan.quark.cn/s/qk404share01",
            fid: "sf_404_vid",
            cookie: "__pus=valid_pus_404; __puus=valid_puus_404",
            preferredQuality: "auto"
        )

        XCTAssertEqual(playback.playableUrl.absoluteString, "https://dl-pc.marco.test/download/resaved_ok.mkv")
        XCTAssertEqual(saveCounter.value, 2, "Expected initial save + 1 re-save after persistent 404/21001")
        XCTAssertEqual(downloadFids.value, ["evicted_fid_1", "evicted_fid_1", "resaved_fid_2"])
    }

    // MARK: 9. Quark Save Task status==2 With Empty save_as_top_fids -> Recover From 0000temp

    func testQuarkSaveStatus2EmptyTopFidsRecoversFromTempFolder() async throws {
        V14QuarkApiMockProtocol.install { request, _ in
            let url = request.url!
            let path = url.path
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let pdirFid = comps?.queryItems?.first(where: { $0.name == "pdir_fid" })?.value ?? ""

            if path == "/1/clouddrive/member" {
                return Self.jsonReply(["status": 200, "code": 0, "data": ["member_type": "SVIP"]])
            }
            if path == "/1/clouddrive/file/sort" && pdirFid == "0" {
                return Self.jsonReply([
                    "status": 200,
                    "code": 0,
                    "data": ["list": [["fid": "temp_dir_dedup", "file_name": "0000temp", "dir": true, "file_type": 0]]],
                ])
            }
            if path == "/1/clouddrive/file/sort" && pdirFid == "temp_dir_dedup" {
                return Self.jsonReply([
                    "status": 200,
                    "code": 0,
                    "data": [
                        "list": [
                            [
                                "fid": "dedup_temp_fid_99",
                                "file_name": "Dune.Part.Two.2160p.HEVC.mkv",
                                "dir": false,
                                "file_type": 1,
                                "size": 4_200_000_000,
                                "updated_at": Int64(Date().timeIntervalSince1970 * 1000),
                            ],
                        ],
                    ],
                ])
            }
            if path == "/1/clouddrive/share/sharepage/save" {
                return Self.jsonReply([
                    "status": 200,
                    "code": 0,
                    "data": ["task_id": "dedup_task_1"],
                ])
            }
            if path == "/1/clouddrive/task" {
                return Self.jsonReply([
                    "status": 200,
                    "code": 0,
                    "data": ["status": 2, "finish": true, "save_as": ["save_as_top_fids": [] as [String]]],
                ])
            }
            if path == "/1/clouddrive/file/download" {
                return Self.jsonReply([
                    "status": 200,
                    "code": 0,
                    "data": [[
                        "fid": "dedup_temp_fid_99",
                        "download_url": "https://dl-pc.marco.test/download/dedup_ok.mkv",
                    ]],
                ])
            }
            if path == "/1/clouddrive/file/v2/play" {
                return Self.jsonReply(["status": 200, "code": 0, "data": ["video_list": []]])
            }
            return Self.jsonReply(["status": 404, "code": 404], statusCode: 404)
        }
        defer { V14QuarkApiMockProtocol.reset() }

        let session = makeMockSession()
        defer { session.invalidateAndCancel() }
        let client = QuarkDriveClient(session: session)

        let fastUri = QuarkDriveClient.buildStablePlayUri(
            pwdId: "qkdedup01",
            fid: "sf_dedup_1",
            pdirFid: "0",
            passcode: "",
            stoken: "stoken_dedup",
            shareFidToken: "sft_dedup",
            fileName: "Dune.Part.Two.2160p.HEVC.mkv"
        )
        let playback = try await client.resolvePlayback(
            shareUrl: fastUri,
            fid: "sf_dedup_1",
            cookie: "__pus=valid_pus_dedup; __puus=valid_puus_dedup",
            preferredQuality: "auto"
        )

        XCTAssertEqual(playback.playableUrl.absoluteString, "https://dl-pc.marco.test/download/dedup_ok.mkv")
    }

    // MARK: 10. CmsClient Disguised .iso (.mkv renamed to .iso) & Transcoded HLS on .iso Filename

    func testCmsClientDisguisedIsoAndTranscodedHlsOnIsoFilenameFallBackCleanly() async throws {
        let mode = Quark412TestBox<String>("disguised_mkv")
        let isoMediaProbeCalls = Quark412TestBox<Int>(0)

        V14QuarkApiMockProtocol.install { request, _ in
            let url = request.url!
            let path = url.path

            if path == "/1/clouddrive/member" {
                return Self.jsonReply(["status": 200, "code": 0, "data": ["member_type": "SVIP"]])
            }
            if path == "/1/clouddrive/file/sort" {
                return Self.jsonReply([
                    "status": 200,
                    "code": 0,
                    "data": ["list": [["fid": "temp_dir_iso", "file_name": "0000temp", "dir": true, "file_type": 0]]],
                ])
            }
            if path == "/1/clouddrive/share/sharepage/save" {
                return Self.jsonReply([
                    "status": 200,
                    "code": 0,
                    "data": ["save_as": ["save_as_top_fids": ["owned_fid_iso"]]],
                ])
            }
            if path == "/1/clouddrive/file/download" {
                if mode.value == "transcoded_hls" {
                    return Self.jsonReply(["status": 403, "code": 23018, "message": "forbidden"], statusCode: 403)
                }
                return Self.jsonReply([
                    "status": 200,
                    "code": 0,
                    "data": [[
                        "fid": "owned_fid_iso",
                        "download_url": "https://dl-pc.marco.test/download/disguised_mkv_body",
                    ]],
                ])
            }
            if path == "/1/clouddrive/file/v2/play" {
                if mode.value == "transcoded_hls" {
                    return Self.jsonReply([
                        "status": 200,
                        "code": 0,
                        "data": [
                            "video_list": [[
                                "resolution": "4k",
                                "available": true,
                                "video_info": [
                                    "available": true,
                                    "height": 2160,
                                    "url": "https://stream.marco.test/hls/iso_transcode.m3u8?token=ok",
                                ],
                            ]],
                        ],
                    ])
                }
                return Self.jsonReply(["status": 200, "code": 0, "data": ["video_list": []]])
            }
            if path == "/download/disguised_mkv_body" {
                isoMediaProbeCalls.withLock { $0 += 1 }
                // EBML Matroska header bytes (NOT ISO9660/UDF)
                var ebml = Data([0x1A, 0x45, 0xDF, 0xA3, 0x9F, 0x42, 0x86, 0x81])
                ebml.append(Data(repeating: 0x00, count: 56))
                return (
                    206,
                    [
                        "Content-Type": "application/octet-stream",
                        "Content-Range": "bytes 0-63/10485760",
                        "Content-Length": "64",
                    ],
                    ebml
                )
            }
            return Self.jsonReply(["status": 404, "code": 404], statusCode: 404)
        }
        defer { V14QuarkApiMockProtocol.reset() }

        let (storage, dir) = try makeTempStorage()
        defer { try? FileManager.default.removeItem(at: dir) }
        try storage.setNetdiskCredential("__pus=valid_pus_iso; __puus=valid_puus_iso", for: .quark)

        let session = makeMockSession()
        defer { session.invalidateAndCancel() }
        let cmsClient = CmsClient(session: session)
        let ftySite = CmsSite(key: "fty_wogg", name: "玩偶哥哥", type: 3, api: "csp_WoGGGuard", ext: "")

        let isoFastUri = QuarkDriveClient.buildStablePlayUri(
            pwdId: "qkiso01",
            fid: "sf_iso_1",
            pdirFid: "0",
            passcode: "",
            stoken: "stoken_iso",
            shareFidToken: "sft_iso",
            fileName: "Avatar.4K.iso"
        )
        let isoEpisode = CmsEpisode(
            name: "Avatar.4K.iso",
            url: isoFastUri,
            originalFileName: "Avatar.4K.iso",
            containerHint: "iso"
        )

        // A. Disguised MKV renamed to .iso falls back to direct stream instead of failing ISO mount
        let disguisedResult = try await cmsClient.resolvePlayableStream(
            site: ftySite,
            lineName: "夸克网盘",
            episode: isoEpisode,
            storage: storage
        )
        XCTAssertEqual(disguisedResult.playableUrl.absoluteString, "https://dl-pc.marco.test/download/disguised_mkv_body")
        XCTAssertNotEqual(disguisedResult.containerHint.lowercased(), "iso", "Failed disguised ISO mount must clear iso hint")
        XCTAssertGreaterThanOrEqual(isoMediaProbeCalls.value, 1)

        // B. Transcoded HLS on .iso filename skips BlurayIsoLease completely
        mode.withLock { $0 = "transcoded_hls" }
        isoMediaProbeCalls.withLock { $0 = 0 }
        let hlsResult = try await cmsClient.resolvePlayableStream(
            site: ftySite,
            lineName: "夸克网盘",
            episode: isoEpisode,
            storage: storage
        )
        XCTAssertEqual(hlsResult.originalUrl, "https://stream.marco.test/hls/iso_transcode.m3u8?token=ok")
        XCTAssertEqual(hlsResult.containerHint, "m3u8")
        XCTAssertEqual(isoMediaProbeCalls.value, 0, "Transcoded HLS stream must never trigger BlurayIsoLease probe")
    }

    // MARK: 10. Quark Metadata HLS Detection, HTML/404 Probe Fallback & Explicit Transcode Mode

    func testQuarkTranscodeMetadataHlsDetectionAndHtmlOr404ProbeFallback() async throws {
        let playPayload: [String: Any] = [
            "data": [
                "video_list": [
                    [
                        "resolution": "4k",
                        "format": "hls",
                        "available": true,
                        "video_info": [
                            "available": true,
                            "height": 2160,
                            "url": "https://cdn.marco.test/play/extless_variant_a",
                        ],
                    ],
                    [
                        "resolution": "super",
                        "available": true,
                        "video_info": [
                            "available": true,
                            "height": 1080,
                            "mime_type": "application/vnd.apple.mpegurl",
                            "url": "https://cdn.marco.test/play/extless_variant_b",
                        ],
                    ],
                    [
                        "resolution": "high",
                        "available": true,
                        "video_info": [
                            "available": true,
                            "height": 720,
                            "url": "https://cdn.marco.test/hls/extless_variant_c",
                        ],
                    ],
                ]
            ]
        ]
        let parsedVariants = QuarkDriveClient.parseTranscodeVariantsDetailed(from: playPayload)
        XCTAssertEqual(parsedVariants.count, 3)
        XCTAssertTrue(parsedVariants.allSatisfy { $0.isHls }, "Metadata format/mime_type and /hls path must mark variants as HLS")

        XCTAssertTrue(QuarkDriveClient.isUnusableProbeResult(status: 404, contentType: "video/mp4"))
        XCTAssertTrue(QuarkDriveClient.isUnusableProbeResult(status: 403, contentType: "video/mp4"))
        XCTAssertTrue(QuarkDriveClient.isUnusableProbeResult(status: 412, contentType: "text/plain"))
        XCTAssertTrue(QuarkDriveClient.isUnusableProbeResult(status: 429, contentType: "text/plain"))
        XCTAssertTrue(QuarkDriveClient.isUnusableProbeResult(status: 502, contentType: "text/html"))
        XCTAssertTrue(QuarkDriveClient.isUnusableProbeResult(status: 200, contentType: "text/html; charset=utf-8"))
        XCTAssertTrue(QuarkDriveClient.isUnusableProbeResult(status: 200, contentType: "application/json"))
        XCTAssertTrue(QuarkDriveClient.isUnusableProbeResult(status: 206, contentType: "application/xml"))
        XCTAssertFalse(QuarkDriveClient.isUnusableProbeResult(status: 206, contentType: "video/mp4"))
        XCTAssertFalse(QuarkDriveClient.isUnusableProbeResult(status: 200, contentType: "text/plain"))
        XCTAssertFalse(QuarkDriveClient.isUnusableProbeResult(status: 200, contentType: "application/vnd.apple.mpegurl"))
        XCTAssertFalse(QuarkDriveClient.isUnusableProbeResult(status: -1, contentType: ""))

        V14QuarkApiMockProtocol.install { request, _ in
            let url = request.url!
            let path = url.path
            if path == "/download/html_error_orig.mkv" {
                return (200, ["Content-Type": "text/html; charset=utf-8"], Data("<!DOCTYPE html><html>blocked</html>".utf8))
            }
            if path == "/play/bad_4k_variant" {
                return (404, ["Content-Type": "text/plain"], Data("Not Found".utf8))
            }
            if path == "/play/good_hls_extless" {
                return (200, ["Content-Type": "application/vnd.apple.mpegurl; charset=utf-8"], Data("#EXTM3U\n".utf8))
            }
            if path == "/1/clouddrive/member" {
                return Self.jsonReply([
                    "status": 200,
                    "code": 0,
                    "data": ["member_type": "SVIP", "total_capacity": 6_000_000_000_000],
                ])
            }
            if path == "/1/clouddrive/file/sort" {
                return Self.jsonReply([
                    "status": 200,
                    "code": 0,
                    "data": ["list": [["fid": "temp_dir_fmt", "file_name": "0000temp", "dir": true, "file_type": 0]]],
                ])
            }
            if path == "/1/clouddrive/share/sharepage/save" {
                return Self.jsonReply([
                    "status": 200,
                    "code": 0,
                    "data": ["save_as": ["save_as_top_fids": ["owned_fid_fmt"]]],
                ])
            }
            if path == "/1/clouddrive/file/download" {
                return Self.jsonReply([
                    "status": 200,
                    "code": 0,
                    "data": [["fid": "owned_fid_fmt", "download_url": "https://drive.quark.cn/download/html_error_orig.mkv"]],
                ])
            }
            if path == "/1/clouddrive/file/v2/play" {
                return Self.jsonReply([
                    "status": 200,
                    "code": 0,
                    "data": [
                        "video_list": [
                            [
                                "resolution": "4k",
                                "available": true,
                                "video_info": [
                                    "available": true,
                                    "height": 2160,
                                    "url": "https://drive.quark.cn/play/bad_4k_variant",
                                ],
                            ],
                            [
                                "resolution": "super",
                                "available": true,
                                "video_info": [
                                    "available": true,
                                    "height": 1080,
                                    "url": "https://drive.quark.cn/play/good_hls_extless",
                                ],
                            ],
                        ]
                    ],
                ])
            }
            return Self.jsonReply(["status": 404, "code": 404], statusCode: 404)
        }
        defer { V14QuarkApiMockProtocol.reset() }

        let session = makeMockSession()
        defer { session.invalidateAndCancel() }
        let client = QuarkDriveClient(session: session)
        let fastUri = QuarkDriveClient.buildStablePlayUri(
            pwdId: "qkfmt01",
            fid: "sf_fmt_1",
            pdirFid: "0",
            passcode: "",
            stoken: "stoken_fmt",
            shareFidToken: "sft_fmt",
            fileName: "Movie.4K.mkv"
        )

        let autoResult = try await client.resolvePlayback(
            shareUrl: fastUri,
            fid: "sf_fmt_1",
            cookie: "__pus=valid_pus_fmt; __puus=valid_puus_fmt",
            preferredQuality: "auto"
        )
        XCTAssertEqual(autoResult.playableUrl.absoluteString, "https://drive.quark.cn/play/good_hls_extless")
        XCTAssertEqual(autoResult.kernelLabel, "夸克转码")
        XCTAssertEqual(autoResult.containerHint, "m3u8", "Extensionless mpegurl transcode must report m3u8 containerHint")

        let forcedTranscode = try await client.resolvePlayback(
            shareUrl: fastUri,
            fid: "sf_fmt_1",
            cookie: "__pus=valid_pus_fmt; __puus=valid_puus_fmt",
            preferredQuality: "transcode"
        )
        XCTAssertEqual(forcedTranscode.playableUrl.absoluteString, "https://drive.quark.cn/play/good_hls_extless")
        XCTAssertEqual(forcedTranscode.containerHint, "m3u8")
    }

    // MARK: 11. Range Proxy Error/HLS Sniffing & LocalHeaderProxyServer UTF-8 BOM Stripping

    func testRangeProxyRejectsNonMediaErrorsAndLocalHeaderProxyStripsM3u8Bom() {
        let mp4Url = URL(string: "https://cdn.marco.test/stream/movie.mp4")!
        let htmlResult = NetdiskRangeProxyServer.inferMediaContentTypeAndExtension(
            contentTypeHint: "video/mp4",
            upstreamContentType: "text/html; charset=utf-8",
            contentDisposition: nil,
            url: mp4Url,
            originalFileName: "movie.mp4"
        )
        XCTAssertEqual(htmlResult.mimeType, "text/html")
        XCTAssertNil(htmlResult.fileExtension)

        let jsonResult = NetdiskRangeProxyServer.inferMediaContentTypeAndExtension(
            contentTypeHint: "video/mp4",
            upstreamContentType: "application/json",
            contentDisposition: nil,
            url: mp4Url,
            originalFileName: "movie.mp4"
        )
        XCTAssertEqual(jsonResult.mimeType, "application/json")

        let m3u8Result = NetdiskRangeProxyServer.inferMediaContentTypeAndExtension(
            contentTypeHint: "video/mp4",
            upstreamContentType: "application/vnd.apple.mpegurl; charset=utf-8",
            contentDisposition: nil,
            url: mp4Url,
            originalFileName: "movie.mp4"
        )
        XCTAssertEqual(m3u8Result.mimeType, "application/vnd.apple.mpegurl")
        XCTAssertEqual(m3u8Result.fileExtension, "m3u8")

        XCTAssertEqual(
            NetdiskRangeProxyServer.sniffPayloadFormat(Data("\u{FEFF}#EXTM3U\n#EXT-X-VERSION:3\n".utf8)),
            .hlsPlaylist
        )
        XCTAssertEqual(
            NetdiskRangeProxyServer.sniffPayloadFormat(Data("<!DOCTYPE html><html>err</html>".utf8)),
            .nonMediaError("text/html")
        )
        XCTAssertEqual(
            NetdiskRangeProxyServer.sniffPayloadFormat(Data("{\"code\":403,\"msg\":\"denied\"}".utf8)),
            .nonMediaError("application/json")
        )
        XCTAssertEqual(
            NetdiskRangeProxyServer.sniffPayloadFormat(Data("<?xml version=\"1.0\"?><Error>AccessDenied</Error>".utf8)),
            .nonMediaError("application/xml")
        )
        XCTAssertEqual(
            NetdiskRangeProxyServer.sniffPayloadFormat(Data("<?xml version=\"1.0\"?><MPD xmlns=\"urn:mpeg:dash:schema:mpd:2011\">".utf8)),
            .unknown
        )
        XCTAssertEqual(
            NetdiskRangeProxyServer.sniffPayloadFormat(Data([0x00, 0x00, 0x00, 0x20, 0x66, 0x74, 0x79, 0x70])),
            .unknown
        )

        let bomPlaylist = "\u{FEFF}#EXTM3U\n#EXT-X-TARGETDURATION:6\n#EXTINF:6.0,\nseg001.ts\n"
        let rewritten = LocalHeaderProxyServer.rewriteM3u8Playlist(
            bomPlaylist,
            baseUrl: URL(string: "https://cdn.marco.test/hls/index.m3u8")!,
            proxyPort: 18080,
            sessionId: "sid-bom"
        )
        let lines = rewritten.components(separatedBy: "\n")
        XCTAssertEqual(lines.first, "#EXTM3U", "Leading UTF-8 BOM must not cause #EXTM3U to be rewritten as a segment URL")
        XCTAssertTrue(lines.contains(where: { $0.contains("/proxy/sid-bom/seg.ts?u=") }))
    }

    // MARK: 12. 256 KiB Disguised-TS Scan, Extensionless Variant M3U8 Rewriting & Inline data: M3U8 Proxy

    func testDisguised256KiBTsOffsetVariantPlaylistRewritingAndInlineDataUriManifest() async throws {
        // 12A. 120 KiB fake PNG header followed by 3 valid 188-byte MPEG-TS packets -> offset == 122_880
        let fakePngPrefixCount = 120 * 1024
        var disguisedPngTs = Data(repeating: 0xAB, count: fakePngPrefixCount + 188 * 3)
        let pngMagic: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        for (i, b) in pngMagic.enumerated() {
            disguisedPngTs[i] = b
        }
        disguisedPngTs[fakePngPrefixCount] = 0x47
        disguisedPngTs[fakePngPrefixCount + 188] = 0x47
        disguisedPngTs[fakePngPrefixCount + 376] = 0x47
        XCTAssertEqual(
            LocalHeaderProxyServer.findDisguisedTsOffset(disguisedPngTs),
            fakePngPrefixCount,
            "Disguised PNG+TS beyond 64 KiB (at 120 KiB) must be stripped within 256 KiB probe window"
        )

        // Incomplete TCP chunk tail inside PNG header MUST wait for 3rd packet (isCompletePayload=false -> 0)
        var partialPngChunk = Data(repeating: 0x11, count: 4096 + 188 + 40)
        for (i, b) in pngMagic.enumerated() {
            partialPngChunk[i] = b
        }
        partialPngChunk[4096] = 0x47
        partialPngChunk[4096 + 188] = 0x47
        XCTAssertEqual(
            LocalHeaderProxyServer.findDisguisedTsOffset(partialPngChunk, isCompletePayload: false),
            0,
            "Intermediate TCP chunk must wait for 3rd TS sync packet rather than locking onto 2 random 0x47 bytes in PNG IDAT"
        )
        XCTAssertEqual(
            LocalHeaderProxyServer.findDisguisedTsOffset(partialPngChunk, isCompletePayload: true),
            4096,
            "Final EOF payload with 2 valid TS packets after PNG header must still strip cleanly"
        )

        // Extended garbage scan (custom obfuscated binary prefix without PNG/JPG magic on seg.ts -> requires 4 valid TS headers)
        let garbagePrefixCount = 84 * 1024
        var garbageTs = Data(repeating: 0x5A, count: garbagePrefixCount + 188 * 4)
        garbageTs[garbagePrefixCount] = 0x47
        garbageTs[garbagePrefixCount + 188] = 0x47
        garbageTs[garbagePrefixCount + 376] = 0x47
        garbageTs[garbagePrefixCount + 564] = 0x47
        XCTAssertEqual(
            LocalHeaderProxyServer.findDisguisedTsOffset(garbageTs, allowExtendedGarbageScan: false),
            0,
            "Default scan without image magic must stay conservative when allowExtendedGarbageScan is false"
        )
        XCTAssertEqual(
            LocalHeaderProxyServer.findDisguisedTsOffset(garbageTs, allowExtendedGarbageScan: true),
            garbagePrefixCount,
            "seg.ts extended garbage scan must locate 4 aligned valid MPEG-TS headers after arbitrary obfuscated header"
        )

        // Real MP4 ftyp header must NEVER be misclassified as disguised TS even if 0x47 bytes appear later
        var fakeMp4WithSync = Data(repeating: 0x00, count: 1024)
        let ftypHeader: [UInt8] = [0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70, 0x69, 0x73, 0x6F, 0x6D]
        for (i, b) in ftypHeader.enumerated() {
            fakeMp4WithSync[i] = b
        }
        fakeMp4WithSync[200] = 0x47
        fakeMp4WithSync[388] = 0x47
        fakeMp4WithSync[576] = 0x47
        fakeMp4WithSync[764] = 0x47
        XCTAssertEqual(
            LocalHeaderProxyServer.findDisguisedTsOffset(fakeMp4WithSync, allowExtendedGarbageScan: true),
            0,
            "Genuine ISO-BMFF/MP4 ftyp stream must never be sliced as disguised MPEG-TS"
        )

        // 12B. Master playlist with extensionless #EXT-X-STREAM-INF variant URI must rewrite to sub.m3u8, NOT seg.ts
        let masterManifest = """
        #EXTM3U
        #EXT-X-VERSION:3
        #EXT-X-STREAM-INF:BANDWIDTH=3200000,RESOLUTION=1920x1080
        v1080/variant_stream?token=fty1
        """
        let rewrittenMaster = LocalHeaderProxyServer.rewriteM3u8Playlist(
            masterManifest,
            baseUrl: URL(string: "https://cdn.marco.test/hls/master.m3u8")!,
            proxyPort: 18080,
            sessionId: "sid-master"
        )
        XCTAssertTrue(
            rewrittenMaster.contains("/proxy/sid-master/sub.m3u8?u="),
            "Extensionless URI after #EXT-X-STREAM-INF must rewrite to sub.m3u8: \(rewrittenMaster)"
        )
        XCTAssertFalse(
            rewrittenMaster.contains("/proxy/sid-master/seg.ts?u="),
            "Variant playlist URI after #EXT-X-STREAM-INF must never rewrite to seg.ts"
        )

        // 12B-ii. AES-128 encrypted HLS playlist must tag key URI with &raw=1 and encrypted segments with &enc=1
        let aesManifest = """
        #EXTM3U
        #EXT-X-VERSION:3
        #EXT-X-KEY:METHOD=AES-128,URI="enc.key"
        #EXTINF:4.0,
        enc_seg01.ts
        #EXT-X-KEY:METHOD=NONE
        #EXTINF:4.0,
        clear_seg02.ts
        """
        let rewrittenAes = LocalHeaderProxyServer.rewriteM3u8Playlist(
            aesManifest,
            baseUrl: URL(string: "https://cdn.marco.test/hls/aes.m3u8")!,
            proxyPort: 18080,
            sessionId: "sid-aes"
        )
        let aesLines = rewrittenAes.components(separatedBy: "\n")
        let keyLine = try XCTUnwrap(aesLines.first(where: { $0.hasPrefix("#EXT-X-KEY:METHOD=AES-128") }))
        XCTAssertTrue(keyLine.contains("&raw=1"), "AES-128 key URI must carry &raw=1: \(keyLine)")
        let segLines = aesLines.filter { $0.hasPrefix("http://127.0.0.1:18080/proxy/sid-aes/") }
        XCTAssertEqual(segLines.count, 2)
        XCTAssertTrue(segLines[0].contains("&enc=1"), "AES-128 encrypted segment must carry &enc=1: \(segLines[0])")
        XCTAssertFalse(segLines[1].contains("&enc=1"), "Clear segment after METHOD=NONE must not carry &enc=1: \(segLines[1])")

        // 12C. Unconditional VOD HLS routing & libmpv proxy retention policy
        XCTAssertTrue(
            CmsClient.shouldRouteThroughHeaderProxy(
                url: URL(string: "https://cdn.marco.test/hls/index.m3u8")!,
                headers: [:],
                stripHlsAds: false,
                isLive: false
            ),
            "VOD HLS must route through LocalHeaderProxyServer even when stripHlsAds is false and headers are empty"
        )
        XCTAssertTrue(
            CmsClient.shouldRetainHeaderProxyForDirectOrMpv(
                originalUrlString: "https://cdn.marco.test/hls/index.m3u8",
                containerHint: ""
            )
        )
        XCTAssertTrue(
            CmsClient.shouldRetainHeaderProxyForDirectOrMpv(
                originalUrlString: "https://cdn.marco.test/play/opaque_token_stream",
                containerHint: ""
            )
        )
        XCTAssertFalse(
            CmsClient.shouldRetainHeaderProxyForDirectOrMpv(
                originalUrlString: "https://cdn.marco.test/vod/clean.mp4",
                containerHint: "mp4",
                headers: ["Referer": "https://cdn.marco.test/"]
            )
        )

        // 12D. Inline data: #EXTM3U decoding & live loopback serving
        let rawInlineM3u8 = "#EXTM3U\n#EXT-X-TARGETDURATION:6\n#EXTINF:6.0,\nhttps://cdn.marco.test/hls/seg0.ts\n#EXT-X-ENDLIST\n"
        let b64Uri = "data:application/vnd.apple.mpegurl;base64," + Data(rawInlineM3u8.utf8).base64EncodedString()
        let decoded = try XCTUnwrap(CmsClient.decodeInlineM3u8DataUri(b64Uri))
        XCTAssertTrue(decoded.hasPrefix("#EXTM3U"))

        let proxy = LocalHeaderProxyServer()
        defer { proxy.stop() }
        let (_, inlineProxyUrl) = try await proxy.registerInlineM3u8WithId(
            manifestText: decoded,
            baseUrl: URL(string: "https://cdn.marco.test/hls/inline.m3u8")!,
            headers: [:]
        )
        let (servedData, servedResp) = try await URLSession.shared.marcoData(from: inlineProxyUrl)
        let httpResp = try XCTUnwrap(servedResp as? HTTPURLResponse)
        XCTAssertEqual(httpResp.statusCode, 200)
        let servedText = String(decoding: servedData, as: UTF8.self)
        XCTAssertTrue(servedText.contains("#EXTM3U"))
        XCTAssertTrue(servedText.contains("/seg.ts?u="))
    }

    // MARK: 13. WEX & Cross-Repo Guard Aliases, Diagnostics & QuickJS Secondary Play + getProxy() Loopback

    func testWexAndCrossRepoGuardAliasesSecondaryPlayOnHttpEpisodeAndJsLocalProxy() async throws {
        // 13A. Direct Guard aliases for WEX (王二小放牛娃) & major cross-repo spiders
        let expectedAdapters: [(String, String)] = [
            ("csp_Wexduoduo", "wexduoduo-v1"),
            ("csp_Wexkanqiu", "wexkanqiu-v1"),
            ("csp_Wexhanxiaoquan", "wexhanxiaoquan-v1"),
            ("csp_Wexjianpian", "wexjianpian-v1"),
            ("csp_Wencai", "wexwencai-v1"),
            ("csp_Guazi", "wexguazi-v1"),
            ("csp_Ikanbot", "wexikanbot-v1"),
            ("csp_Duboku", "wexduboku-v1"),
        ]
        for (api, expectedAdapter) in expectedAdapters {
            let site = CmsSite(key: api.lowercased(), name: api, type: 3, api: api)
            XCTAssertEqual(
                site.guardAdapterKey,
                expectedAdapter,
                "Expected \(api) to map to QuickJS Guard adapter \(expectedAdapter)"
            )
            XCTAssertFalse(site.isHeuristicJarFallbackOnly)
        }

        // 13B. WEX netdisk vs VOD classification in CspBridge.isNetdiskSite
        XCTAssertTrue(CspBridge.isNetdiskSite(CmsSite(key: "wex_dd", name: "多多", type: 3, api: "csp_Wexduoduo")))
        XCTAssertTrue(CspBridge.isNetdiskSite(CmsSite(key: "wex_lj", name: "雷鲸", type: 3, api: "csp_Wexleijing")))
        XCTAssertFalse(CspBridge.isNetdiskSite(CmsSite(key: "wex_kq", name: "看球", type: 3, api: "csp_Wexkanqiu")))
        XCTAssertFalse(CspBridge.isNetdiskSite(CmsSite(key: "wex_hxq", name: "韩小圈", type: 3, api: "csp_Wexhanxiaoquan")))

        // 13C. Heuristic JAR badge & user-facing Chinese playback diagnostics
        let unadaptedJarSite = CmsSite(
            key: "unknown_jar",
            name: "某未知加密源",
            type: 3,
            api: "csp_SomeProprietaryEncryptedSpider",
            jar: "https://jar.marco.test/custom_spider.jar"
        )
        XCTAssertTrue(unadaptedJarSite.isHeuristicJarFallbackOnly)
        let diagJar = MarcoError.friendlyPlaybackDiagnostic(
            "libmpv error (-17): unrecognized file format",
            site: unadaptedJarSite,
            lineName: "蓝光1"
        )
        XCTAssertTrue(diagJar.contains("Android 加密 JAR"), "Expected JAR diagnostic hint, got: \(diagJar)")

        let diagNetdisk = MarcoError.friendlyPlaybackDiagnostic(
            "unrecognized file format",
            site: nil,
            lineName: "夸克4K原画"
        )
        XCTAssertTrue(diagNetdisk.contains("网盘线路返回了非视频响应"), "Expected netdisk diagnostic hint, got: \(diagNetdisk)")

        let diagXg = MarcoError.friendlyPlaybackDiagnostic("tvbox-xg://play/12345")
        XCTAssertTrue(diagXg.contains("tvbox-xg"), "Expected P2P protocol diagnostic, got: \(diagXg)")

        // 13D. Secondary spider.play execution on an https:// episode URL + live JS getProxy() loopback callback
        let jsSpiderScript = #"""
        function init(cfg) {}
        function home(filter) { return JSON.stringify({ class: [], list: [] }); }
        function homeVod() { return JSON.stringify({ list: [] }); }
        function category(tid, pg, filter, extend) { return JSON.stringify({ list: [] }); }
        function detail(id) { return JSON.stringify({ list: [] }); }
        function search(wd, quick, pg) { return JSON.stringify({ list: [] }); }
        function play(flag, id, flags) {
            var base = (typeof getProxy === 'function') ? getProxy() : globalThis.__proxyAddress;
            return JSON.stringify({
                parse: 0,
                url: base + '&media_id=ep99&format=.m3u8'
            });
        }
        function proxy(params) {
            var mid = (params && params.media_id) ? params.media_id : 'missing';
            var m3u8 = '#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:6\n#EXTINF:6.0,\nhttps://cdn.marco.test/seg/' + mid + '.ts\n#EXT-X-ENDLIST\n';
            return [200, 'application/vnd.apple.mpegurl', m3u8];
        }
        export default { init, home, homeVod, category, detail, search, play, proxy };
        """#
        let extData = try JSONSerialization.data(withJSONObject: ["script": jsSpiderScript])
        let extJson = String(decoding: extData, as: UTF8.self)
        let localJsSite = CmsSite(
            key: "test_js_secondary_play_proxy",
            name: "测试JS二次解析代理源",
            type: 3,
            api: "csp_LocalScript.js",
            ext: extJson
        )
        // Episode URL starts with https:// (so episode.isDirectPlayable == true), yet requires spider.play()!
        let httpWrappedEp = CmsEpisode(
            name: "第1集",
            url: "https://api.marco.test/vod/encrypted_ep?id=99"
        )
        XCTAssertTrue(httpWrappedEp.isDirectPlayable)

        let cmsClient = CmsClient()
        let resolvedPlay = try await cmsClient.resolvePlayableStream(
            site: localJsSite,
            lineName: "默认",
            episode: httpWrappedEp
        )
        XCTAssertNotEqual(
            resolvedPlay.playableUrl.absoluteString,
            httpWrappedEp.url,
            "CmsClient.resolvePlayableStream must execute QuickJS playerContent even when episode URL starts with https://"
        )
        XCTAssertTrue(
            resolvedPlay.playableUrl.host == "127.0.0.1",
            "Expected spider getProxy() loopback URL, got \(resolvedPlay.playableUrl)"
        )

        let (proxyBody, proxyResp) = try await URLSession.shared.marcoData(from: resolvedPlay.playableUrl)
        let proxyHttp = try XCTUnwrap(proxyResp as? HTTPURLResponse)
        XCTAssertEqual(proxyHttp.statusCode, 200)
        let playlistText = String(decoding: proxyBody, as: UTF8.self)
        XCTAssertTrue(playlistText.contains("#EXTM3U"))
        XCTAssertTrue(playlistText.contains("ep99.ts"))

        // 13E. DRPY2-style playParse returning {parse: 1, jx: 0, url: decodeURIComponent(id)} on an
        // already-direct signed .m3u8 URL MUST preserve %2B/%26/%3D signatures and skip jx/sniffer stalls.
        let drpyStyleScript = #"""
        function init(cfg) {}
        function play(flag, id, flags) {
            return JSON.stringify({ parse: 1, jx: 0, url: decodeURIComponent(id) });
        }
        export default { init, play };
        """#
        let drpyStyleExt = String(decoding: try JSONSerialization.data(withJSONObject: ["script": drpyStyleScript]), as: UTF8.self)
        let drpyStyleSite = CmsSite(
            key: "test_drpy_direct_signed_m3u8",
            name: "测试DRPY签名直链保护",
            type: 3,
            api: "csp_LocalScript.js",
            ext: drpyStyleExt
        )
        let signedM3u8Url = "https://cdn.marco.test/hls/signed_master.m3u8?sig=a%2Bb%26c%3Dd"
        let poisonParse = CmsParse(
            name: "不应被调用的JSON解析",
            url: "http://127.0.0.1:9/unreachable_jx?url=",
            type: 1
        )
        let signedResolved = try await cmsClient.resolvePlayableStream(
            site: drpyStyleSite,
            lineName: "默认",
            episode: CmsEpisode(name: "第1集", url: signedM3u8Url),
            parses: [poisonParse]
        )
        XCTAssertEqual(
            signedResolved.playableUrl.absoluteString,
            signedM3u8Url,
            "Direct signed .m3u8 URL must retain percent-encoded query signature and skip poison JSON jx parse"
        )
    }

    // MARK: 14. LanConfigServer Multi-Format Local File Upload & Expect: 100-continue Support

    func testLanConfigServerMultiFormatLocalFileUploadAndExpect100Continue() async throws {
        let html = LanConfigServer.buildMobileWebConsoleHtml(fullUrl: "http://127.0.0.1:18888/configure/tok")
        XCTAssertTrue(html.contains("id=\"uploadBtn\""))
        XCTAssertTrue(html.contains("id=\"uploadStatusBox\""))
        XCTAssertTrue(html.contains("fileContent:"))
        XCTAssertTrue(html.contains(".m3u"))

        let (storage, dir) = try makeTempStorage()
        defer { try? FileManager.default.removeItem(at: dir) }

        let server = LanConfigServer(storage: storage, cmsClient: CmsClient())
        let port = try await server.start(loopbackOnly: true)
        defer { server.stop() }

        let pushUrl = URL(string: "\(server.configureUrl(forHost: "127.0.0.1"))/push")!

        // 14A. Upload local TVBox Subscription JSON via fileContent + fileName
        let subConfigText = #"{"sites":[{"key":"lan_s1","name":"局域网本地源","type":1,"api":"https://cms.marco.test/api.php/provide/vod/"}]}"#
        var subReq = URLRequest(url: pushUrl)
        subReq.httpMethod = "POST"
        subReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        subReq.httpBody = try JSONSerialization.data(withJSONObject: [
            "fileContent": subConfigText,
            "fileName": "fantaiying_local.json",
            "name": "",
        ])
        let (subRespData, subResp) = try await URLSession.shared.marcoData(for: subReq)
        XCTAssertEqual((subResp as? HTTPURLResponse)?.statusCode, 200)
        let subJson = try XCTUnwrap(JSONSerialization.jsonObject(with: subRespData) as? [String: Any])
        XCTAssertEqual(subJson["ok"] as? Bool, true)
        XCTAssertTrue(storage.subscriptions().contains(where: { $0.name.contains("fantaiying_local") }))

        // 14B. Upload local M3U live playlist via fileContent + fileName
        let m3uText = "#EXTM3U\n#EXTINF:-1 group-title=\"央视\",测试综合\nhttps://live.marco.test/ch1.m3u8\n"
        var liveReq = URLRequest(url: pushUrl)
        liveReq.httpMethod = "POST"
        liveReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        liveReq.httpBody = try JSONSerialization.data(withJSONObject: [
            "fileContent": m3uText,
            "fileName": "living_room.m3u",
        ])
        let (liveRespData, liveResp) = try await URLSession.shared.marcoData(for: liveReq)
        XCTAssertEqual((liveResp as? HTTPURLResponse)?.statusCode, 200)
        let liveJson = try XCTUnwrap(JSONSerialization.jsonObject(with: liveRespData) as? [String: Any])
        XCTAssertEqual(liveJson["ok"] as? Bool, true)
        XCTAssertTrue(
            storage.standaloneLiveSources(isPrivate: false).contains(where: { $0.name == "living_room" })
        )

        // 14C. Raw TCP POST with Expect: 100-continue header must receive 100 Continue + 200 OK
        let expectBody = try JSONSerialization.data(withJSONObject: [
            "fileContent": "#EXTM3U\n#EXTINF:-1,高清测试\nhttps://live.marco.test/ch2.m3u8\n",
            "fileName": "expect100.m3u8",
        ])
        let rawResponse: String = try await Task.detached {
            var readStream: InputStream?
            var writeStream: OutputStream?
            Stream.getStreamsToHost(
                withName: "127.0.0.1",
                port: Int(port),
                inputStream: &readStream,
                outputStream: &writeStream
            )
            guard let inStream = readStream, let outStream = writeStream else {
                throw MarcoError.networkFailure("Failed to open loopback streams")
            }
            inStream.open()
            outStream.open()
            defer {
                inStream.close()
                outStream.close()
            }

            let headerOnly = [
                "POST \(server.tokenPath)/push HTTP/1.1",
                "Host: 127.0.0.1:\(port)",
                "Content-Type: application/json",
                "Expect: 100-continue",
                "Content-Length: \(expectBody.count)",
                "Connection: close",
                "",
                "",
            ].joined(separator: "\r\n")
            let headerBytes = [UInt8](headerOnly.utf8)
            var sent = 0
            while sent < headerBytes.count {
                let n = headerBytes.withUnsafeBytes { ptr in
                    outStream.write(ptr.bindMemory(to: UInt8.self).baseAddress! + sent, maxLength: headerBytes.count - sent)
                }
                if n <= 0 { break }
                sent += n
            }

            // Wait briefly for 100 Continue before sending body (just like Safari / URLSession does!)
            var collected = Data()
            var buf = [UInt8](repeating: 0, count: 4096)
            let deadline = Date().addingTimeInterval(3.0)
            while Date() < deadline {
                if inStream.hasBytesAvailable {
                    let r = inStream.read(&buf, maxLength: buf.count)
                    if r > 0 {
                        collected.append(buf, count: r)
                        if String(decoding: collected, as: UTF8.self).contains("100 Continue") {
                            break
                        }
                    } else {
                        break
                    }
                } else {
                    Thread.sleep(forTimeInterval: 0.01)
                }
            }

            let bodyBytes = [UInt8](expectBody)
            var bodySent = 0
            while bodySent < bodyBytes.count {
                let n = bodyBytes.withUnsafeBytes { ptr in
                    outStream.write(ptr.bindMemory(to: UInt8.self).baseAddress! + bodySent, maxLength: bodyBytes.count - bodySent)
                }
                if n <= 0 { break }
                bodySent += n
            }

            let respDeadline = Date().addingTimeInterval(5.0)
            while Date() < respDeadline {
                let r = inStream.read(&buf, maxLength: buf.count)
                if r > 0 {
                    collected.append(buf, count: r)
                } else if r == 0 {
                    break
                } else {
                    break
                }
            }
            return String(decoding: collected, as: UTF8.self)
        }.value

        XCTAssertTrue(rawResponse.contains("100 Continue"), "Expected HTTP/1.1 100 Continue, got: \(rawResponse)")
        XCTAssertTrue(rawResponse.contains("200 OK"), "Expected final HTTP/1.1 200 OK, got: \(rawResponse)")
        XCTAssertTrue(
            storage.standaloneLiveSources(isPrivate: false).contains(where: { $0.name == "expect100" })
        )
    }
}
