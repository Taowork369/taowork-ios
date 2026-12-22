// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MarcoIOSCore
import XCTest

private final class MockDownloadResolverURLProtocol: URLProtocol {
    static var responseBodyByURL: [String: Data] = [:]
    static var contentTypeByURL: [String: String] = [:]

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let key = request.url?.absoluteString ?? ""
        let body = Self.responseBodyByURL[key] ?? Data("mock-video-bytes".utf8)
        let ct = Self.contentTypeByURL[key] ?? "video/mp4"
        let headers: [String: String] = [
            "Content-Type": ct,
            "Content-Length": "\(body.count)",
        ]
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: headers
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if request.httpMethod?.uppercased() != "HEAD" {
            client?.urlProtocol(self, didLoad: body)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

final class DownloadResolverAndBadgeTests: XCTestCase {
    private func makeTempStorage() throws -> (IOSStorageManager, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("marco_dl_resolve_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let storage = IOSStorageManager(storageDirectory: dir)
        return (storage, dir)
    }

    func testParseDownloadURLHandlesProtocolRelativeUnicodeAndRejectsSpiderIds() {
        XCTAssertNil(DownloadManager.parseDownloadURL("123456-1-1"))
        XCTAssertNil(DownloadManager.parseDownloadURL("quark://share/abc"))
        XCTAssertEqual(
            DownloadManager.parseDownloadURL("//cdn.example/video/ep1.m3u8")?.absoluteString,
            "https://cdn.example/video/ep1.m3u8"
        )
        XCTAssertNotNil(
            DownloadManager.parseDownloadURL("https://cdn.example/电影/第 1 集.mp4?token=abc")
        )
    }

    func testShouldResolveBeforeDirectDownloadDetectsSpidersWebPagesAndDirectStreams() {
        let spiderSite = CmsSite(key: "sp1", name: "Spider", type: 3, api: "csp_Demo")
        let spiderTask = DownloadTask(
            id: "t1",
            siteKey: "sp1",
            siteName: "Spider",
            videoId: "v1",
            title: "Demo",
            episodeName: "第1集",
            episodeIndex: 0,
            sourceUrl: "998877-1-1",
            sourceSite: spiderSite
        )
        XCTAssertTrue(DownloadManager.shouldResolveBeforeDirectDownload(task: spiderTask))

        let directSite = CmsSite(key: "cms1", name: "CMS", type: 1, api: "https://cms.example/api.php")
        let directM3u8Task = DownloadTask(
            id: "t2",
            siteKey: "cms1",
            siteName: "CMS",
            videoId: "v2",
            title: "Direct",
            episodeName: "第1集",
            episodeIndex: 0,
            sourceUrl: "https://cdn.example/stream/index.m3u8",
            sourceSite: directSite
        )
        XCTAssertFalse(DownloadManager.shouldResolveBeforeDirectDownload(task: directM3u8Task))

        let webPageTask = DownloadTask(
            id: "t3",
            siteKey: "cms1",
            siteName: "CMS",
            videoId: "v3",
            title: "Web",
            episodeName: "第1集",
            episodeIndex: 0,
            sourceUrl: "https://play.example/watch/123.html",
            sourceSite: directSite
        )
        XCTAssertTrue(DownloadManager.shouldResolveBeforeDirectDownload(task: webPageTask))
    }

    func testSpiderEpisodeResolvesViaStreamResolverAndDeleteEmitsBadgeSyncEvent() async throws {
        final class EventCollector: @unchecked Sendable {
            private let lock = NSLock()
            private var items: [DownloadProgressEvent] = []
            func append(_ ev: DownloadProgressEvent) {
                lock.lock()
                items.append(ev)
                lock.unlock()
            }
            func containsDeleteMarker(taskId: String) -> Bool {
                lock.lock()
                defer { lock.unlock() }
                return items.contains {
                    $0.taskId == taskId && $0.error == DownloadManager.deletedEventMarker
                }
            }
        }

        let (storage, dir) = try makeTempStorage()
        defer { try? FileManager.default.removeItem(at: dir) }

        let resolvedMediaUrl = "https://cdn.example/resolved/ep01.mp4"
        MockDownloadResolverURLProtocol.responseBodyByURL[resolvedMediaUrl] = Data(repeating: 0x5A, count: 2048)
        MockDownloadResolverURLProtocol.contentTypeByURL[resolvedMediaUrl] = "video/mp4"

        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [MockDownloadResolverURLProtocol.self]
        let session = URLSession(configuration: cfg)
        let collector = EventCollector()

        let manager = DownloadManager(
            storage: storage,
            downloadsDirectory: dir.appendingPathComponent("dl", isDirectory: true),
            session: session,
            onProgress: { ev in
                collector.append(ev)
            },
            streamResolver: { task in
                XCTAssertEqual(task.sourceUrl, "spider-play-id-01")
                return DownloadResolvedStream(
                    url: resolvedMediaUrl,
                    headers: ["Referer": "https://cdn.example/"]
                )
            }
        )

        let spiderSite = CmsSite(key: "sp", name: "Spider", type: 3, api: "csp_Test")
        let task = DownloadTask(
            id: "sp_v1_l0_0",
            siteKey: "sp",
            siteName: "Spider",
            videoId: "v1",
            title: "TestShow",
            episodeName: "第01集",
            episodeIndex: 0,
            sourceUrl: "spider-play-id-01",
            sourceSite: spiderSite
        )

        let queued = await manager.enqueue(task)
        XCTAssertEqual(queued.status, .queued)
        await manager.waitUntilFinished(taskId: task.id)

        let afterDone = await manager.allTasks(includePrivate: false)
        XCTAssertEqual(afterDone.count, 1)
        XCTAssertEqual(afterDone[0].status, .completed)
        XCTAssertEqual(afterDone[0].error, "")
        XCTAssertEqual(afterDone[0].receivedBytes, 2048)

        // Delete task and confirm deletedEventMarker fires and task count drops to 0 immediately
        await manager.delete(taskId: task.id, removeFiles: true)
        let afterDelete = await manager.allTasks(includePrivate: false)
        XCTAssertTrue(afterDelete.isEmpty)
        XCTAssertTrue(storage.downloadTasks().isEmpty)

        XCTAssertTrue(
            collector.containsDeleteMarker(taskId: task.id),
            "DownloadManager.delete must emit deletedEventMarker so Library badge updates immediately"
        )
    }
}
