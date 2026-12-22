// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only
// Marco Movie iOS — Standalone Online Subtitle Search, Lazy Download, Archive Unpacking & API Connectivity Service

import Compression
import CoreFoundation
import Darwin
import Foundation

// MARK: - Online Subtitle Provider & Credentials Models

public enum OnlineSubtitleProvider: String, CaseIterable, Codable, Hashable, Sendable {
    case assrt
    case openSubtitles
    case custom

    public var displayName: String {
        switch self {
        case .assrt: return "射手网 (ASSRT)"
        case .openSubtitles: return "OpenSubtitles"
        case .custom: return "自定义字幕 API"
        }
    }

    public var shortLabel: String {
        switch self {
        case .assrt: return "射手网"
        case .openSubtitles: return "OpenSubtitles"
        case .custom: return "自定义"
        }
    }
}

public struct OnlineSubtitleCredentials: Equatable, Sendable {
    public let assrtToken: String
    public let openSubtitlesApiKey: String
    public let customApiUrl: String
    public let customApiKey: String

    public init(
        assrtToken: String = "",
        openSubtitlesApiKey: String = "",
        customApiUrl: String = "",
        customApiKey: String = ""
    ) {
        self.assrtToken = assrtToken.trimmingCharacters(in: .whitespacesAndNewlines)
        self.openSubtitlesApiKey = openSubtitlesApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.customApiUrl = customApiUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        self.customApiKey = customApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func load(from storage: IOSStorageManager, isPrivateSpace: Bool = false) -> OnlineSubtitleCredentials {
        OnlineSubtitleCredentials(
            assrtToken: storage.assrtApiToken(isPrivateSpace: isPrivateSpace),
            openSubtitlesApiKey: storage.openSubtitlesApiKey(isPrivateSpace: isPrivateSpace),
            customApiUrl: storage.customSubtitleApiUrl(isPrivateSpace: isPrivateSpace),
            customApiKey: storage.customSubtitleApiKey(isPrivateSpace: isPrivateSpace)
        )
    }

    public var configuredProviders: [OnlineSubtitleProvider] {
        var out: [OnlineSubtitleProvider] = []
        if !assrtToken.isEmpty { out.append(.assrt) }
        if !openSubtitlesApiKey.isEmpty { out.append(.openSubtitles) }
        if !customApiUrl.isEmpty { out.append(.custom) }
        return out
    }

    public var hasAnyConfigured: Bool {
        !configuredProviders.isEmpty
    }
}

public struct OnlineSubtitleCandidate: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: String
    public let provider: OnlineSubtitleProvider
    public let title: String
    public let language: String
    public let format: String
    public let downloadUrl: String
    public let providerDetailId: String
    public let openSubtitlesFileId: Int?
    public let headers: [String: String]
    public let voteScore: Double
    public let downloadCount: Int
    public let score: Double

    public init(
        id: String,
        provider: OnlineSubtitleProvider,
        title: String,
        language: String = "",
        format: String = "",
        downloadUrl: String = "",
        providerDetailId: String = "",
        openSubtitlesFileId: Int? = nil,
        headers: [String: String] = [:],
        voteScore: Double = 0,
        downloadCount: Int = 0,
        score: Double = 0.5
    ) {
        self.id = id
        self.provider = provider
        self.title = title
        self.language = language
        self.format = format
        self.downloadUrl = downloadUrl
        self.providerDetailId = providerDetailId
        self.openSubtitlesFileId = openSubtitlesFileId
        self.headers = headers
        self.voteScore = voteScore
        self.downloadCount = downloadCount
        self.score = score
    }
}

public struct OnlineSubtitleProviderSearchReport: Equatable, Sendable {
    public let provider: OnlineSubtitleProvider
    public let candidateCount: Int
    public let errorMessage: String?

    public init(provider: OnlineSubtitleProvider, candidateCount: Int, errorMessage: String? = nil) {
        self.provider = provider
        self.candidateCount = candidateCount
        self.errorMessage = errorMessage
    }
}

public struct OnlineSubtitleSearchResponse: Equatable, Sendable {
    public let query: String
    public let candidates: [OnlineSubtitleCandidate]
    public let reports: [OnlineSubtitleProviderSearchReport]
    public let missingCredentials: Bool

    public init(
        query: String,
        candidates: [OnlineSubtitleCandidate],
        reports: [OnlineSubtitleProviderSearchReport],
        missingCredentials: Bool
    ) {
        self.query = query
        self.candidates = candidates
        self.reports = reports
        self.missingCredentials = missingCredentials
    }
}

public struct OnlineSubtitleDownloadResult: Equatable, Sendable {
    public let candidate: OnlineSubtitleCandidate
    public let track: ExternalSubtitleTrack
    public let localUtf8FileUrl: URL
    public let rawUtf8Text: String
    public let cues: [SubtitleCueItem]
    public let detectedEncoding: String
    public let wasArchiveUnpacked: Bool
    public let summaryText: String

    public init(
        candidate: OnlineSubtitleCandidate,
        track: ExternalSubtitleTrack,
        localUtf8FileUrl: URL,
        rawUtf8Text: String,
        cues: [SubtitleCueItem],
        detectedEncoding: String,
        wasArchiveUnpacked: Bool,
        summaryText: String
    ) {
        self.candidate = candidate
        self.track = track
        self.localUtf8FileUrl = localUtf8FileUrl
        self.rawUtf8Text = rawUtf8Text
        self.cues = cues
        self.detectedEncoding = detectedEncoding
        self.wasArchiveUnpacked = wasArchiveUnpacked
        self.summaryText = summaryText
    }
}

public struct OnlineSubtitleConnectivityStatus: Equatable, Sendable {
    public let provider: OnlineSubtitleProvider
    public let isConfigured: Bool
    public let isReachable: Bool
    public let message: String

    public init(provider: OnlineSubtitleProvider, isConfigured: Bool, isReachable: Bool, message: String) {
        self.provider = provider
        self.isConfigured = isConfigured
        self.isReachable = isReachable
        self.message = message
    }
}

// MARK: - Redirect & Cross-Origin Credential Guard Delegate

private final class OnlineSubtitleRedirectGuardDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let allowPrivateNetwork: Bool

    init(allowPrivateNetwork: Bool) {
        self.allowPrivateNetwork = allowPrivateNetwork
        super.init()
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let nextUrl = request.url,
              (try? OnlineSubtitleSearchService.validateDownloadUrl(
                  nextUrl.absoluteString,
                  allowPrivateNetwork: allowPrivateNetwork
              )) != nil
        else {
            completionHandler(nil)
            return
        }

        var sanitized = request
        if let prevUrl = response.url ?? task.currentRequest?.url,
           !OnlineSubtitleSearchService.isSameOrigin(prevUrl, nextUrl)
        {
            sanitized.setValue(nil, forHTTPHeaderField: "Authorization")
            sanitized.setValue(nil, forHTTPHeaderField: "X-API-Key")
            sanitized.setValue(nil, forHTTPHeaderField: "Api-Key")
            sanitized.setValue(nil, forHTTPHeaderField: "Cookie")
        }
        completionHandler(sanitized)
    }
}

// MARK: - Standalone Online Subtitle Search Service

/// Standalone online subtitle search & materialization service usable by all iOS users without AI Lab unlock.
/// - Supports ASSRT (射手网), OpenSubtitles REST API v1, and user-configured Custom Subtitle Search APIs.
/// - Performs **lazy download link resolution** so searching never burns OpenSubtitles daily download quota
///   or issues unnecessary detail requests until the user explicitly selects a candidate.
/// - Enforces strict per-hop redirect SSRF protection (blocking loopback, RFC 1918, CGNAT, link-local,
///   IPv4-mapped IPv6, and alternate IPv4 encodings for third-party providers) and strips sensitive headers on cross-origin redirects.
/// - Automatically unpacks `.zip` / bounded `.gz` archives with path-traversal & decompression-bomb protection,
///   decodes legacy charsets (UTF-8 / UTF-16 / GB18030 / Big5 / Shift-JIS / EUC-KR), and writes clean UTF-8 files.
/// - Strictly enforces Privacy Space fuse (`guard !isPrivateSpace`).
public final class OnlineSubtitleSearchService: @unchecked Sendable {
    public typealias HttpFetcher = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

    public static let maxSubtitleDownloadBytes: Int = 24 * 1024 * 1024

    private static let assrtSearchEndpoint = "https://api.assrt.net/v1/sub/search"
    private static let assrtDetailEndpoint = "https://api.assrt.net/v1/sub/detail"
    private static let openSubtitlesSearchEndpoint = "https://api.opensubtitles.com/api/v1/subtitles"
    private static let openSubtitlesDownloadEndpoint = "https://api.opensubtitles.com/api/v1/download"
    private static let supportedSubtitleExtensions: Set<String> = ["ass", "ssa", "srt", "vtt"]

    private static let sxeRegex = try! NSRegularExpression(
        pattern: #"(?<![A-Za-z0-9])S0?(\d{1,2})\s*[.\-_ ]*E(?:P)?0?(\d{1,4})(?![A-Za-z0-9])"#,
        options: [.caseInsensitive]
    )
    private static let zhEpRegex = try! NSRegularExpression(
        pattern: #"第\s*0?(\d{1,4})\s*[集话話回期]"#,
        options: []
    )
    private static let epTokenRegex = try! NSRegularExpression(
        pattern: #"(?<![A-Za-z0-9])E(?:P)?\s*0?(\d{1,4})(?![A-Za-z0-9])"#,
        options: [.caseInsensitive]
    )

    private let injectedSession: URLSession?
    private let ownedPublicSession: URLSession?
    private let ownedCustomSession: URLSession?
    private let httpFetcher: HttpFetcher?
    private let outputDirectory: URL?

    public init(
        session: URLSession? = nil,
        httpFetcher: HttpFetcher? = nil,
        outputDirectory: URL? = nil
    ) {
        self.injectedSession = session
        self.httpFetcher = httpFetcher
        self.outputDirectory = outputDirectory
        if session == nil && httpFetcher == nil {
            let publicCfg = URLSessionConfiguration.ephemeral
            publicCfg.timeoutIntervalForRequest = 12
            publicCfg.timeoutIntervalForResource = 30
            publicCfg.httpShouldSetCookies = false
            self.ownedPublicSession = URLSession(
                configuration: publicCfg,
                delegate: OnlineSubtitleRedirectGuardDelegate(allowPrivateNetwork: false),
                delegateQueue: nil
            )

            let customCfg = URLSessionConfiguration.ephemeral
            customCfg.timeoutIntervalForRequest = 12
            customCfg.timeoutIntervalForResource = 30
            customCfg.httpShouldSetCookies = false
            self.ownedCustomSession = URLSession(
                configuration: customCfg,
                delegate: OnlineSubtitleRedirectGuardDelegate(allowPrivateNetwork: true),
                delegateQueue: nil
            )
        } else {
            self.ownedPublicSession = nil
            self.ownedCustomSession = nil
        }
    }

    deinit {
        ownedPublicSession?.invalidateAndCancel()
        ownedCustomSession?.invalidateAndCancel()
    }

    // MARK: - Stage 1: Lightweight Multi-Provider Search (Zero Quota Burn)

    public func searchSubtitles(
        query rawQuery: String,
        year: String = "",
        seasonNumber: Int? = nil,
        episodeIndex: Int? = nil,
        preferredProviders: [OnlineSubtitleProvider]? = nil,
        credentials: OnlineSubtitleCredentials,
        isPrivateSpace: Bool = false
    ) async throws -> OnlineSubtitleSearchResponse {
        guard !isPrivateSpace else {
            throw MarcoError.unsupported("隐私空间安全熔断：已禁止在线字幕联网检索")
        }

        let cleanQuery = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanQuery.isEmpty else {
            return OnlineSubtitleSearchResponse(
                query: "",
                candidates: [],
                reports: [],
                missingCredentials: !credentials.hasAnyConfigured
            )
        }

        let requestedProviders = (preferredProviders?.isEmpty == false)
            ? preferredProviders!
            : OnlineSubtitleProvider.allCases

        let activeProviders = requestedProviders.filter { provider in
            switch provider {
            case .assrt: return !credentials.assrtToken.isEmpty
            case .openSubtitles: return !credentials.openSubtitlesApiKey.isEmpty
            case .custom: return !credentials.customApiUrl.isEmpty
            }
        }

        guard !activeProviders.isEmpty else {
            return OnlineSubtitleSearchResponse(
                query: cleanQuery,
                candidates: [],
                reports: [],
                missingCredentials: true
            )
        }

        let cleanYear = year.trimmingCharacters(in: .whitespacesAndNewlines)
        var allCandidates: [OnlineSubtitleCandidate] = []
        var reports: [OnlineSubtitleProviderSearchReport] = []

        await withTaskGroup(of: (OnlineSubtitleProviderSearchReport, [OnlineSubtitleCandidate]).self) { group in
            for provider in activeProviders {
                group.addTask {
                    switch provider {
                    case .assrt:
                        return await self.searchAssrt(
                            query: cleanQuery,
                            episodeIndex: episodeIndex,
                            token: credentials.assrtToken
                        )
                    case .openSubtitles:
                        return await self.searchOpenSubtitles(
                            query: cleanQuery,
                            year: cleanYear,
                            seasonNumber: seasonNumber,
                            episodeIndex: episodeIndex,
                            apiKey: credentials.openSubtitlesApiKey
                        )
                    case .custom:
                        return await self.searchCustomApi(
                            query: cleanQuery,
                            year: cleanYear,
                            seasonNumber: seasonNumber,
                            episodeIndex: episodeIndex,
                            endpointUrl: credentials.customApiUrl,
                            apiKey: credentials.customApiKey
                        )
                    }
                }
            }

            for await (report, found) in group {
                reports.append(report)
                allCandidates.append(contentsOf: found)
            }
        }

        // Deduplicate by candidate id and sort deterministically by relevance score
        var seen = Set<String>()
        var deduped: [OnlineSubtitleCandidate] = []
        for cand in allCandidates {
            if seen.insert(cand.id).inserted {
                deduped.append(cand)
            }
        }
        deduped.sort { lhs, rhs in
            if abs(lhs.score - rhs.score) > 0.001 { return lhs.score > rhs.score }
            if lhs.downloadCount != rhs.downloadCount { return lhs.downloadCount > rhs.downloadCount }
            return lhs.title < rhs.title
        }

        let providerOrder = Dictionary(uniqueKeysWithValues: OnlineSubtitleProvider.allCases.enumerated().map { ($1, $0) })
        reports.sort { (providerOrder[$0.provider] ?? 99) < (providerOrder[$1.provider] ?? 99) }

        return OnlineSubtitleSearchResponse(
            query: cleanQuery,
            candidates: deduped,
            reports: reports,
            missingCredentials: false
        )
    }

    // MARK: - Stage 2: On-Demand Download, Lazy Link Resolution, Unpack & UTF-8 Materialization

    public func downloadAndMaterialize(
        candidate: OnlineSubtitleCandidate,
        credentials: OnlineSubtitleCredentials,
        episodeIndex: Int? = nil,
        isPrivateSpace: Bool = false
    ) async throws -> OnlineSubtitleDownloadResult {
        guard !isPrivateSpace else {
            throw MarcoError.unsupported("隐私空间安全熔断：已禁止下载在线字幕")
        }

        let allSecrets = [credentials.assrtToken, credentials.openSubtitlesApiKey, credentials.customApiKey]
        let resolvedTarget = try await resolveDownloadTarget(
            for: candidate,
            credentials: credentials,
            secretsToRedact: allSecrets
        )
        let allowPrivate = (candidate.provider == .custom)
        let validatedUrl = try Self.validateDownloadUrl(
            resolvedTarget.urlString,
            allowPrivateNetwork: allowPrivate
        )

        var req = URLRequest(url: validatedUrl, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        req.httpMethod = "GET"
        for (k, v) in resolvedTarget.headers {
            req.setValue(v, forHTTPHeaderField: k)
        }

        let rawBytes: Data
        let http: HTTPURLResponse
        do {
            (rawBytes, http) = try await performRequest(req, allowPrivateNetwork: allowPrivate)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw MarcoError.networkFailure("字幕下载失败：\(sanitizeMessage(error.localizedDescription, secrets: allSecrets))")
        }

        if let finalUrl = http.url,
           (try? Self.validateDownloadUrl(finalUrl.absoluteString, allowPrivateNetwork: allowPrivate)) == nil
        {
            throw MarcoError.unsupported("已拦截指向本地或内网地址的字幕重定向")
        }
        guard (200...299).contains(http.statusCode) else {
            throw MarcoError.networkFailure("字幕下载失败（HTTP \(http.statusCode)）")
        }
        guard !rawBytes.isEmpty else {
            throw MarcoError.invalidFormat("下载的字幕文件为空")
        }
        guard rawBytes.count <= Self.maxSubtitleDownloadBytes else {
            throw MarcoError.invalidFormat("字幕文件超过 24 MB 安全大小上限")
        }

        let unpacked = try Self.unpackAndDecode(
            data: rawBytes,
            fileNameHint: resolvedTarget.fileNameHint.isEmpty ? candidate.title : resolvedTarget.fileNameHint,
            episodeIndex: episodeIndex
        )

        let outputFormat: String = {
            if unpacked.format == "vtt" { return "vtt" }
            if unpacked.format == "ass" || unpacked.format == "ssa" { return "ass" }
            return "srt"
        }()

        let fileContent: String = {
            if outputFormat == "ass" {
                return unpacked.rawText
            }
            if outputFormat == "vtt" {
                return SubtitleDocumentCodec.serializeWebVtt(unpacked.cues, style: .bilingualZhTop)
            }
            return SubtitleDocumentCodec.serializeSrt(unpacked.cues, style: .bilingualZhTop)
        }()

        let localFileUrl = try writeUtf8SubtitleFile(
            content: fileContent,
            baseName: candidate.title.isEmpty ? unpacked.fileName : candidate.title,
            episodeIndex: episodeIndex,
            fileExtension: outputFormat
        )

        let displayName = candidate.title.isEmpty ? unpacked.fileName : candidate.title
        let trackTitle = "在线 · \(candidate.provider.shortLabel) · \(displayName)"
        let track = ExternalSubtitleTrack(
            title: trackTitle,
            language: candidate.language.isEmpty ? "zh" : candidate.language,
            format: outputFormat,
            url: localFileUrl.absoluteString,
            headers: [:],
            isDefault: true,
            allowInvalidCert: false
        )

        var parts = [
            candidate.provider.shortLabel,
            "\(unpacked.cues.count) 条字幕",
            "\(unpacked.detectedEncoding) → UTF-8",
        ]
        if unpacked.wasArchiveUnpacked {
            parts.append("已自动解包")
        }

        return OnlineSubtitleDownloadResult(
            candidate: candidate,
            track: track,
            localUtf8FileUrl: localFileUrl,
            rawUtf8Text: fileContent,
            cues: unpacked.cues,
            detectedEncoding: unpacked.detectedEncoding,
            wasArchiveUnpacked: unpacked.wasArchiveUnpacked,
            summaryText: parts.joined(separator: " · ")
        )
    }

    // MARK: - Stage 3: API Connectivity Verification

    public func testConnectivity(
        credentials: OnlineSubtitleCredentials,
        isPrivateSpace: Bool = false
    ) async -> [OnlineSubtitleConnectivityStatus] {
        guard !isPrivateSpace else {
            return OnlineSubtitleProvider.allCases.map {
                OnlineSubtitleConnectivityStatus(
                    provider: $0,
                    isConfigured: false,
                    isReachable: false,
                    message: "隐私空间已熔断外部字幕网络请求"
                )
            }
        }

        var statuses: [OnlineSubtitleConnectivityStatus] = []
        for provider in OnlineSubtitleProvider.allCases {
            switch provider {
            case .assrt:
                guard !credentials.assrtToken.isEmpty else {
                    statuses.append(OnlineSubtitleConnectivityStatus(
                        provider: .assrt,
                        isConfigured: false,
                        isReachable: false,
                        message: "未配置 Token"
                    ))
                    continue
                }
                let (report, found) = await searchAssrt(query: "Inception", episodeIndex: nil, token: credentials.assrtToken)
                if let err = report.errorMessage {
                    statuses.append(OnlineSubtitleConnectivityStatus(
                        provider: .assrt,
                        isConfigured: true,
                        isReachable: false,
                        message: err
                    ))
                } else {
                    statuses.append(OnlineSubtitleConnectivityStatus(
                        provider: .assrt,
                        isConfigured: true,
                        isReachable: true,
                        message: "连通正常（返回 \(found.count) 条测试结果）"
                    ))
                }

            case .openSubtitles:
                guard !credentials.openSubtitlesApiKey.isEmpty else {
                    statuses.append(OnlineSubtitleConnectivityStatus(
                        provider: .openSubtitles,
                        isConfigured: false,
                        isReachable: false,
                        message: "未配置 API Key"
                    ))
                    continue
                }
                let (report, found) = await searchOpenSubtitles(
                    query: "Inception",
                    year: "",
                    seasonNumber: nil,
                    episodeIndex: nil,
                    apiKey: credentials.openSubtitlesApiKey
                )
                if let err = report.errorMessage {
                    statuses.append(OnlineSubtitleConnectivityStatus(
                        provider: .openSubtitles,
                        isConfigured: true,
                        isReachable: false,
                        message: err
                    ))
                } else {
                    statuses.append(OnlineSubtitleConnectivityStatus(
                        provider: .openSubtitles,
                        isConfigured: true,
                        isReachable: true,
                        message: "连通正常（返回 \(found.count) 条测试结果）"
                    ))
                }

            case .custom:
                guard !credentials.customApiUrl.isEmpty else {
                    statuses.append(OnlineSubtitleConnectivityStatus(
                        provider: .custom,
                        isConfigured: false,
                        isReachable: false,
                        message: "未配置自定义接口地址"
                    ))
                    continue
                }
                let (report, found) = await searchCustomApi(
                    query: "Inception",
                    year: "",
                    seasonNumber: nil,
                    episodeIndex: nil,
                    endpointUrl: credentials.customApiUrl,
                    apiKey: credentials.customApiKey
                )
                if let err = report.errorMessage {
                    statuses.append(OnlineSubtitleConnectivityStatus(
                        provider: .custom,
                        isConfigured: true,
                        isReachable: false,
                        message: err
                    ))
                } else {
                    statuses.append(OnlineSubtitleConnectivityStatus(
                        provider: .custom,
                        isConfigured: true,
                        isReachable: true,
                        message: "连通正常（返回 \(found.count) 条测试结果）"
                    ))
                }
            }
        }
        return statuses
    }

    // MARK: - Provider Search Implementations

    private func searchAssrt(
        query: String,
        episodeIndex: Int?,
        token: String
    ) async -> (OnlineSubtitleProviderSearchReport, [OnlineSubtitleCandidate]) {
        var components = URLComponents(string: Self.assrtSearchEndpoint)
        components?.queryItems = [
            URLQueryItem(name: "token", value: token),
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "cnt", value: "15"),
            URLQueryItem(name: "no_muxer", value: "1"),
        ]
        guard let url = components?.url else {
            return (OnlineSubtitleProviderSearchReport(provider: .assrt, candidateCount: 0, errorMessage: "射手网请求地址无效"), [])
        }

        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        req.httpMethod = "GET"
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, http) = try await performRequest(req, allowPrivateNetwork: false)
            if http.statusCode == 401 || http.statusCode == 403 {
                return (OnlineSubtitleProviderSearchReport(provider: .assrt, candidateCount: 0, errorMessage: "射手网 Token 无效或已过期"), [])
            }
            guard (200...299).contains(http.statusCode) else {
                return (OnlineSubtitleProviderSearchReport(provider: .assrt, candidateCount: 0, errorMessage: "射手网返回 HTTP \(http.statusCode)"), [])
            }
            guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                return (OnlineSubtitleProviderSearchReport(provider: .assrt, candidateCount: 0, errorMessage: "射手网响应格式异常"), [])
            }
            if let status = Self.parseIntValue(root["status"]), status != 0 {
                let errmsg = Self.cleanText(root["errmsg"])
                let safeMsg = errmsg.isEmpty ? "射手网接口拒绝请求（状态码 \(status)）" : sanitizeMessage(errmsg, secrets: [token])
                return (OnlineSubtitleProviderSearchReport(provider: .assrt, candidateCount: 0, errorMessage: safeMsg), [])
            }
            let subMap = root["sub"] as? [String: Any]
            let subs = (subMap?["subs"] as? [[String: Any]]) ?? []
            var out: [OnlineSubtitleCandidate] = []
            for item in subs.prefix(15) {
                let subId = Self.cleanText(item["id"])
                let title = Self.firstNonEmpty(
                    Self.cleanText(item["native_name"]),
                    Self.cleanText(item["videoname"]),
                    Self.cleanText(item["filename"]),
                    query
                )
                let lang = Self.extractAssrtLanguage(from: item["lang"])
                let format = Self.firstNonEmpty(
                    Self.cleanText(item["subtype"]).lowercased(),
                    Self.fileExtensionLower(from: Self.cleanText(item["filename"]))
                )
                let directUrl = Self.cleanText(item["url"])
                let voteScore = Self.parseDoubleValue(item["vote_score"]) ?? 0
                let dlCount = Self.parseIntValue(item["down_count"]) ?? 0

                guard !directUrl.isEmpty || !subId.isEmpty else { continue }
                let score = Self.scoreCandidate(
                    title: title,
                    language: lang,
                    format: format,
                    query: query,
                    episodeIndex: episodeIndex,
                    voteScore: voteScore
                )
                out.append(
                    OnlineSubtitleCandidate(
                        id: "assrt|\(subId.isEmpty ? directUrl : subId)",
                        provider: .assrt,
                        title: title,
                        language: lang,
                        format: format,
                        downloadUrl: directUrl,
                        providerDetailId: subId,
                        openSubtitlesFileId: nil,
                        headers: [:],
                        voteScore: voteScore,
                        downloadCount: dlCount,
                        score: score
                    )
                )
            }
            return (OnlineSubtitleProviderSearchReport(provider: .assrt, candidateCount: out.count), out)
        } catch {
            let safe = sanitizeMessage(error.localizedDescription, secrets: [token])
            return (OnlineSubtitleProviderSearchReport(provider: .assrt, candidateCount: 0, errorMessage: safe), [])
        }
    }

    private func searchOpenSubtitles(
        query: String,
        year: String,
        seasonNumber: Int?,
        episodeIndex: Int?,
        apiKey: String
    ) async -> (OnlineSubtitleProviderSearchReport, [OnlineSubtitleCandidate]) {
        var components = URLComponents(string: Self.openSubtitlesSearchEndpoint)
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "query", value: query),
            URLQueryItem(name: "languages", value: "zh-cn,zh-tw,en"),
        ]
        if let season = seasonNumber, season > 0 {
            queryItems.append(URLQueryItem(name: "season_number", value: "\(season)"))
        }
        if let ep = episodeIndex, ep > 0 {
            queryItems.append(URLQueryItem(name: "episode_number", value: "\(ep)"))
        }
        if !year.isEmpty {
            queryItems.append(URLQueryItem(name: "year", value: year))
        }
        components?.queryItems = queryItems
        guard let url = components?.url else {
            return (OnlineSubtitleProviderSearchReport(provider: .openSubtitles, candidateCount: 0, errorMessage: "OpenSubtitles 请求地址无效"), [])
        }

        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        req.httpMethod = "GET"
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("MarcoMovieIOS v1.0", forHTTPHeaderField: "User-Agent")
        req.setValue(apiKey, forHTTPHeaderField: "Api-Key")

        do {
            let (data, http) = try await performRequest(req, allowPrivateNetwork: false)
            if http.statusCode == 401 || http.statusCode == 403 {
                return (OnlineSubtitleProviderSearchReport(provider: .openSubtitles, candidateCount: 0, errorMessage: "OpenSubtitles API Key 无效"), [])
            }
            if http.statusCode == 429 {
                return (OnlineSubtitleProviderSearchReport(provider: .openSubtitles, candidateCount: 0, errorMessage: "OpenSubtitles 请求过于频繁，请稍后重试"), [])
            }
            guard (200...299).contains(http.statusCode) else {
                return (OnlineSubtitleProviderSearchReport(provider: .openSubtitles, candidateCount: 0, errorMessage: "OpenSubtitles 返回 HTTP \(http.statusCode)"), [])
            }
            guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let list = root["data"] as? [[String: Any]]
            else {
                return (OnlineSubtitleProviderSearchReport(provider: .openSubtitles, candidateCount: 0), [])
            }

            var out: [OnlineSubtitleCandidate] = []
            for entry in list.prefix(15) {
                let entryId = Self.cleanText(entry["id"])
                let attrs = (entry["attributes"] as? [String: Any]) ?? entry
                let feature = attrs["feature_details"] as? [String: Any]
                let files = (attrs["files"] as? [[String: Any]]) ?? []
                let firstFile = files.first

                let title = Self.firstNonEmpty(
                    Self.cleanText(attrs["release"]),
                    Self.cleanText(firstFile?["file_name"]),
                    Self.cleanText(feature?["title"]),
                    query
                )
                let lang = Self.cleanText(attrs["language"])
                let format = Self.firstNonEmpty(
                    Self.fileExtensionLower(from: Self.cleanText(firstFile?["file_name"])),
                    Self.cleanText(attrs["format"]).lowercased(),
                    "srt"
                )
                let directUrl = Self.firstNonEmpty(
                    Self.cleanText(attrs["download_url"]),
                    Self.cleanText(firstFile?["url"]),
                    Self.cleanText(attrs["url"])
                )
                let fileId = Self.parseIntValue(firstFile?["file_id"])
                let dlCount = Self.parseIntValue(attrs["download_count"]) ?? 0
                let ratings = Self.parseDoubleValue(attrs["ratings"]) ?? 0

                guard !directUrl.isEmpty || fileId != nil else { continue }
                let score = Self.scoreCandidate(
                    title: title,
                    language: lang,
                    format: format,
                    query: query,
                    episodeIndex: episodeIndex,
                    voteScore: ratings
                )
                out.append(
                    OnlineSubtitleCandidate(
                        id: "opensubtitles|\(entryId.isEmpty ? (fileId.map(String.init) ?? directUrl) : entryId)",
                        provider: .openSubtitles,
                        title: title,
                        language: lang,
                        format: format,
                        downloadUrl: directUrl,
                        providerDetailId: entryId,
                        openSubtitlesFileId: fileId,
                        headers: ["User-Agent": "MarcoMovieIOS v1.0"],
                        voteScore: ratings,
                        downloadCount: dlCount,
                        score: score
                    )
                )
            }
            return (OnlineSubtitleProviderSearchReport(provider: .openSubtitles, candidateCount: out.count), out)
        } catch {
            let safe = sanitizeMessage(error.localizedDescription, secrets: [apiKey])
            return (OnlineSubtitleProviderSearchReport(provider: .openSubtitles, candidateCount: 0, errorMessage: safe), [])
        }
    }

    private func searchCustomApi(
        query: String,
        year: String,
        seasonNumber: Int?,
        episodeIndex: Int?,
        endpointUrl: String,
        apiKey: String
    ) async -> (OnlineSubtitleProviderSearchReport, [OnlineSubtitleCandidate]) {
        guard let validatedBase = try? Self.validateDownloadUrl(endpointUrl, allowPrivateNetwork: true),
              var components = URLComponents(url: validatedBase, resolvingAgainstBaseURL: false)
        else {
            return (OnlineSubtitleProviderSearchReport(provider: .custom, candidateCount: 0, errorMessage: "自定义接口地址格式无效（仅支持 http/https）"), [])
        }

        var items = components.queryItems ?? []
        items.append(URLQueryItem(name: "q", value: query))
        if !year.isEmpty {
            items.append(URLQueryItem(name: "year", value: year))
        }
        if let season = seasonNumber, season > 0 {
            items.append(URLQueryItem(name: "season", value: "\(season)"))
        }
        if let ep = episodeIndex, ep > 0 {
            items.append(URLQueryItem(name: "episode", value: "\(ep)"))
        }
        components.queryItems = items
        guard let url = components.url else {
            return (OnlineSubtitleProviderSearchReport(provider: .custom, candidateCount: 0, errorMessage: "自定义接口查询拼接失败"), [])
        }

        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        req.httpMethod = "GET"
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if !apiKey.isEmpty {
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            req.setValue(apiKey, forHTTPHeaderField: "X-API-Key")
        }

        do {
            let (data, http) = try await performRequest(req, allowPrivateNetwork: true)
            if http.statusCode == 401 || http.statusCode == 403 {
                return (OnlineSubtitleProviderSearchReport(provider: .custom, candidateCount: 0, errorMessage: "自定义字幕 API 鉴权失败（HTTP \(http.statusCode)）"), [])
            }
            guard (200...299).contains(http.statusCode) else {
                return (OnlineSubtitleProviderSearchReport(provider: .custom, candidateCount: 0, errorMessage: "自定义字幕 API 返回 HTTP \(http.statusCode)"), [])
            }
            let jsonObj = try JSONSerialization.jsonObject(with: data)
            let rawItems: [[String: Any]] = {
                if let arr = jsonObj as? [[String: Any]] {
                    return arr
                }
                if let dict = jsonObj as? [String: Any] {
                    if let r = dict["results"] as? [[String: Any]] { return r }
                    if let d = dict["data"] as? [[String: Any]] { return d }
                    if let s = dict["subs"] as? [[String: Any]] { return s }
                    if let l = dict["list"] as? [[String: Any]] { return l }
                    if let sub = dict["sub"] as? [String: Any], let s = sub["subs"] as? [[String: Any]] { return s }
                }
                return []
            }()

            var out: [OnlineSubtitleCandidate] = []
            for (idx, item) in rawItems.prefix(20).enumerated() {
                let rawUrl = Self.firstNonEmpty(
                    Self.cleanText(item["url"]),
                    Self.cleanText(item["download_url"]),
                    Self.cleanText(item["downloadUrl"]),
                    Self.cleanText(item["link"])
                )
                guard !rawUrl.isEmpty else { continue }
                let resolvedUrl: String = {
                    if let abs = URL(string: rawUrl), abs.scheme != nil {
                        return abs.absoluteString
                    }
                    if let rel = URL(string: rawUrl, relativeTo: validatedBase)?.absoluteURL {
                        return rel.absoluteString
                    }
                    return rawUrl
                }()
                let title = Self.firstNonEmpty(
                    Self.cleanText(item["title"]),
                    Self.cleanText(item["name"]),
                    Self.cleanText(item["filename"]),
                    Self.cleanText(item["native_name"]),
                    "\(query) #\(idx + 1)"
                )
                let lang = Self.firstNonEmpty(
                    Self.cleanText(item["lang"]),
                    Self.cleanText(item["language"])
                )
                let format = Self.firstNonEmpty(
                    Self.cleanText(item["format"]).lowercased(),
                    Self.cleanText(item["ext"]).lowercased(),
                    Self.fileExtensionLower(from: title),
                    Self.fileExtensionLower(from: resolvedUrl)
                )
                let itemId = Self.firstNonEmpty(Self.cleanText(item["id"]), resolvedUrl)
                var headers: [String: String] = [:]
                if let rawHeaders = item["headers"] as? [String: Any] {
                    for (hk, hv) in rawHeaders {
                        let s = Self.cleanText(hv)
                        if !s.isEmpty { headers[hk] = s }
                    }
                }
                // Match exact (scheme, host, port) before forwarding API Key to prevent HTTPS -> HTTP downgrade leakage
                if !apiKey.isEmpty,
                   let dlUrl = URL(string: resolvedUrl),
                   Self.isSameOrigin(dlUrl, validatedBase)
                {
                    if headers["Authorization"] == nil {
                        headers["Authorization"] = "Bearer \(apiKey)"
                    }
                    if headers["X-API-Key"] == nil {
                        headers["X-API-Key"] = apiKey
                    }
                }
                let score = Self.scoreCandidate(
                    title: title,
                    language: lang,
                    format: format,
                    query: query,
                    episodeIndex: episodeIndex,
                    voteScore: Self.parseDoubleValue(item["score"]) ?? 0
                )
                out.append(
                    OnlineSubtitleCandidate(
                        id: "custom|\(itemId)",
                        provider: .custom,
                        title: title,
                        language: lang,
                        format: format,
                        downloadUrl: resolvedUrl,
                        providerDetailId: itemId,
                        openSubtitlesFileId: nil,
                        headers: headers,
                        voteScore: 0,
                        downloadCount: Self.parseIntValue(item["downloads"]) ?? 0,
                        score: score
                    )
                )
            }
            return (OnlineSubtitleProviderSearchReport(provider: .custom, candidateCount: out.count), out)
        } catch {
            let safe = sanitizeMessage(error.localizedDescription, secrets: [apiKey])
            return (OnlineSubtitleProviderSearchReport(provider: .custom, candidateCount: 0, errorMessage: safe), [])
        }
    }

    // MARK: - Lazy Download Link Resolution

    private struct ResolvedDownloadTarget {
        let urlString: String
        let fileNameHint: String
        let headers: [String: String]
    }

    private func resolveDownloadTarget(
        for candidate: OnlineSubtitleCandidate,
        credentials: OnlineSubtitleCredentials,
        secretsToRedact: [String]
    ) async throws -> ResolvedDownloadTarget {
        if !candidate.downloadUrl.isEmpty {
            return ResolvedDownloadTarget(
                urlString: candidate.downloadUrl,
                fileNameHint: candidate.title,
                headers: candidate.headers
            )
        }

        switch candidate.provider {
        case .assrt:
            guard !candidate.providerDetailId.isEmpty else {
                throw MarcoError.invalidFormat("缺少射手网字幕详情 ID")
            }
            guard !credentials.assrtToken.isEmpty else {
                throw MarcoError.unsupported("请先配置射手网 Token")
            }
            var components = URLComponents(string: Self.assrtDetailEndpoint)
            components?.queryItems = [
                URLQueryItem(name: "token", value: credentials.assrtToken),
                URLQueryItem(name: "id", value: candidate.providerDetailId),
            ]
            guard let detailUrl = components?.url else {
                throw MarcoError.invalidFormat("射手网详情地址无效")
            }
            var req = URLRequest(url: detailUrl, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
            req.httpMethod = "GET"
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            let data: Data
            let http: HTTPURLResponse
            do {
                (data, http) = try await performRequest(req, allowPrivateNetwork: false)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw MarcoError.networkFailure("获取射手网字幕详情失败：\(sanitizeMessage(error.localizedDescription, secrets: secretsToRedact))")
            }
            guard (200...299).contains(http.statusCode),
                  let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            else {
                throw MarcoError.networkFailure("获取射手网字幕下载地址失败（HTTP \(http.statusCode)）")
            }
            if let status = Self.parseIntValue(root["status"]), status != 0 {
                let errmsg = Self.cleanText(root["errmsg"])
                let safeMsg = errmsg.isEmpty
                    ? "射手网拒绝返回下载地址（状态码 \(status)）"
                    : sanitizeMessage(errmsg, secrets: secretsToRedact)
                throw MarcoError.networkFailure(safeMsg)
            }
            guard let subMap = root["sub"] as? [String: Any],
                  let subs = subMap["subs"] as? [[String: Any]],
                  let first = subs.first
            else {
                throw MarcoError.networkFailure("射手网字幕详情为空")
            }
            let fileName = Self.firstNonEmpty(
                Self.cleanText(first["filename"]),
                Self.cleanText(first["native_name"]),
                candidate.title
            )
            let resolvedUrl: String = {
                let direct = Self.cleanText(first["url"])
                if !direct.isEmpty { return direct }
                if let fileList = first["filelist"] as? [[String: Any]] {
                    for f in fileList {
                        let u = Self.cleanText(f["url"])
                        if !u.isEmpty { return u }
                    }
                }
                return ""
            }()
            guard !resolvedUrl.isEmpty else {
                throw MarcoError.networkFailure("该条射手网记录未提供可下载文件链接")
            }
            return ResolvedDownloadTarget(urlString: resolvedUrl, fileNameHint: fileName, headers: [:])

        case .openSubtitles:
            guard let fileId = candidate.openSubtitlesFileId else {
                throw MarcoError.invalidFormat("缺少 OpenSubtitles 文件 ID")
            }
            guard !credentials.openSubtitlesApiKey.isEmpty else {
                throw MarcoError.unsupported("请先配置 OpenSubtitles API Key")
            }
            guard let dlEndpoint = URL(string: Self.openSubtitlesDownloadEndpoint) else {
                throw MarcoError.invalidFormat("OpenSubtitles 下载接口地址无效")
            }
            var req = URLRequest(url: dlEndpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue("MarcoMovieIOS v1.0", forHTTPHeaderField: "User-Agent")
            req.setValue(credentials.openSubtitlesApiKey, forHTTPHeaderField: "Api-Key")
            req.httpBody = try JSONSerialization.data(withJSONObject: ["file_id": fileId])

            let data: Data
            let http: HTTPURLResponse
            do {
                (data, http) = try await performRequest(req, allowPrivateNetwork: false)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw MarcoError.networkFailure("解析 OpenSubtitles 下载链接失败：\(sanitizeMessage(error.localizedDescription, secrets: secretsToRedact))")
            }
            if http.statusCode == 406 || http.statusCode == 429 {
                throw MarcoError.networkFailure("OpenSubtitles 今日下载配额已达上限或触发限流")
            }
            guard (200...299).contains(http.statusCode),
                  let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            else {
                throw MarcoError.networkFailure("解析 OpenSubtitles 下载链接失败（HTTP \(http.statusCode)）")
            }
            let link = Self.cleanText(root["link"])
            let fileName = Self.firstNonEmpty(Self.cleanText(root["file_name"]), candidate.title)
            guard !link.isEmpty else {
                throw MarcoError.networkFailure("OpenSubtitles 未返回有效下载链接")
            }
            return ResolvedDownloadTarget(
                urlString: link,
                fileNameHint: fileName,
                headers: ["User-Agent": "MarcoMovieIOS v1.0"]
            )

        case .custom:
            throw MarcoError.invalidFormat("该条自定义字幕缺少下载地址")
        }
    }

    // MARK: - Archive Unpacking & Multi-Charset Decoding

    public struct UnpackedSubtitle: Equatable, Sendable {
        public let fileName: String
        public let format: String
        public let rawText: String
        public let detectedEncoding: String
        public let cues: [SubtitleCueItem]
        public let wasArchiveUnpacked: Bool
    }

    public static func unpackAndDecode(
        data: Data,
        fileNameHint: String = "",
        episodeIndex: Int? = nil
    ) throws -> UnpackedSubtitle {
        guard !data.isEmpty else {
            throw MarcoError.invalidFormat("字幕文件内容为空")
        }

        var workingData = data
        var resolvedName = fileNameHint.trimmingCharacters(in: .whitespacesAndNewlines)
        var wasUnpacked = false

        if MarcoZipArchiveReader.isZipData(data) {
            let entries = try MarcoZipArchiveReader.extractAll(from: data)
            let picked = try selectBestSubtitleEntry(from: entries, episodeIndex: episodeIndex)
            workingData = picked.data
            resolvedName = (picked.name as NSString).lastPathComponent
            wasUnpacked = true
        }

        if isGzipData(workingData) {
            workingData = try boundedGunzip(workingData, maxBytes: maxSubtitleDownloadBytes)
            wasUnpacked = true
            if resolvedName.lowercased().hasSuffix(".gz") {
                resolvedName = String(resolvedName.dropLast(3))
            }
        }

        guard !workingData.isEmpty else {
            throw MarcoError.invalidFormat("解压后的字幕内容为空")
        }
        guard workingData.count <= maxSubtitleDownloadBytes else {
            throw MarcoError.invalidFormat("解压后的字幕文件超过 24 MB 安全上限")
        }

        let encodingLabel = detectEncodingLabel(workingData)
        let decodedText = SubtitleDocumentCodec.decodeSubtitleData(workingData)
        let cues = SubtitleDocumentCodec.parse(decodedText)
        guard !cues.isEmpty else {
            throw MarcoError.invalidFormat("未能解析出有效字幕时间轴（支持 SRT / ASS / SSA / VTT）")
        }

        let format = inferSubtitleFormat(fileName: resolvedName, text: decodedText)
        if resolvedName.isEmpty {
            resolvedName = "subtitle.\(format)"
        }

        return UnpackedSubtitle(
            fileName: resolvedName,
            format: format,
            rawText: decodedText,
            detectedEncoding: encodingLabel,
            cues: cues,
            wasArchiveUnpacked: wasUnpacked
        )
    }

    /// Streaming RFC 1952 GZIP inflate strictly capped at `maxBytes` to prevent decompression-bomb OOMs.
    private static func boundedGunzip(_ data: Data, maxBytes: Int) throws -> Data {
        let bytes = [UInt8](data)
        guard bytes.count >= 18, bytes[0] == 0x1F, bytes[1] == 0x8B, bytes[2] == 0x08 else {
            throw MarcoError.invalidFormat("无效的 GZIP 字幕压缩包")
        }
        let flg = bytes[3]
        var idx = 10
        if (flg & 0x04) != 0 {
            guard idx + 2 <= bytes.count else { throw MarcoError.invalidFormat("GZIP 扩展头损坏") }
            let xlen = Int(bytes[idx]) | (Int(bytes[idx + 1]) << 8)
            idx += 2 + xlen
        }
        if (flg & 0x08) != 0 {
            while idx < bytes.count && bytes[idx] != 0 { idx += 1 }
            idx += 1
        }
        if (flg & 0x10) != 0 {
            while idx < bytes.count && bytes[idx] != 0 { idx += 1 }
            idx += 1
        }
        if (flg & 0x02) != 0 { idx += 2 }
        guard idx < bytes.count - 8 else {
            throw MarcoError.invalidFormat("GZIP 字幕压缩流不完整")
        }

        let rawDeflate = Data(bytes[idx..<(bytes.count - 8)])
        if rawDeflate.isEmpty { return Data() }

        let streamPtr = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { streamPtr.deallocate() }
        let initStatus = compression_stream_init(streamPtr, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB)
        guard initStatus != COMPRESSION_STATUS_ERROR else {
            throw MarcoError.invalidFormat("GZIP 字幕解压初始化失败")
        }
        defer { compression_stream_destroy(streamPtr) }

        let chunkSize = 64 * 1024
        let dstBuf = UnsafeMutablePointer<UInt8>.allocate(capacity: chunkSize)
        defer { dstBuf.deallocate() }

        var output = Data()
        var exceededLimit = false
        var failedDecode = false

        rawDeflate.withUnsafeBytes { rawBuf in
            guard let baseAddr = rawBuf.bindMemory(to: UInt8.self).baseAddress else {
                failedDecode = true
                return
            }
            streamPtr.pointee.src_ptr = baseAddr
            streamPtr.pointee.src_size = rawDeflate.count

            while true {
                streamPtr.pointee.dst_ptr = dstBuf
                streamPtr.pointee.dst_size = chunkSize
                let status = compression_stream_process(streamPtr, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                let produced = chunkSize - streamPtr.pointee.dst_size
                if produced > 0 {
                    if output.count + produced > maxBytes {
                        exceededLimit = true
                        return
                    }
                    output.append(dstBuf, count: produced)
                }
                if status == COMPRESSION_STATUS_END {
                    return
                }
                if status == COMPRESSION_STATUS_ERROR {
                    failedDecode = true
                    return
                }
                if produced == 0 && streamPtr.pointee.src_size == 0 {
                    if output.isEmpty { failedDecode = true }
                    return
                }
            }
        }

        if exceededLimit {
            throw MarcoError.invalidFormat("解压后的字幕文件超过 24 MB 安全上限")
        }
        if failedDecode {
            throw MarcoError.invalidFormat("GZIP 字幕压缩包解压失败")
        }
        return output
    }

    private static func selectBestSubtitleEntry(
        from entries: [MarcoZipEntry],
        episodeIndex: Int?
    ) throws -> MarcoZipEntry {
        var candidates: [MarcoZipEntry] = []
        for entry in entries where !entry.data.isEmpty {
            let rawName = entry.name
            if rawName.contains("..") || rawName.hasPrefix("/") || rawName.contains("__MACOSX/") {
                continue
            }
            let base = (rawName as NSString).lastPathComponent
            if base.hasPrefix("._") { continue }

            let ext = fileExtensionLower(from: base)
            if supportedSubtitleExtensions.contains(ext) {
                candidates.append(entry)
            } else if ext == "gz" {
                let inner = String(base.dropLast(3))
                if supportedSubtitleExtensions.contains(fileExtensionLower(from: inner)) {
                    candidates.append(entry)
                }
            }
        }

        guard !candidates.isEmpty else {
            throw MarcoError.invalidFormat("ZIP 压缩包内未找到支持的字幕文件（.ass / .ssa / .srt / .vtt）")
        }

        let ranked = candidates.sorted { lhs, rhs in
            let lScore = scoreZipEntry(lhs, episodeIndex: episodeIndex)
            let rScore = scoreZipEntry(rhs, episodeIndex: episodeIndex)
            if lScore != rScore { return lScore > rScore }
            if lhs.data.count != rhs.data.count { return lhs.data.count > rhs.data.count }
            return lhs.name < rhs.name
        }
        return ranked[0]
    }

    private static func scoreZipEntry(_ entry: MarcoZipEntry, episodeIndex: Int?) -> Int {
        let lower = (entry.name as NSString).lastPathComponent.lowercased()
        let effective = lower.hasSuffix(".gz") ? String(lower.dropLast(3)) : lower
        let ext = fileExtensionLower(from: effective)

        var score = 0
        switch ext {
        case "ass", "ssa": score += 40
        case "srt": score += 30
        case "vtt": score += 20
        default: break
        }

        if lower.contains("双语") || lower.contains("简英") || lower.contains("中英")
            || lower.contains("bilingual") || lower.contains("chs&eng") || lower.contains("zh-cn")
        {
            score += 36
        } else if lower.contains("chs") || lower.contains("简体") || lower.contains("简中")
            || lower.contains(".sc.") || lower.contains("zh")
        {
            score += 28
        } else if lower.contains("cht") || lower.contains("繁体") || lower.contains("zh-tw")
            || lower.contains("big5")
        {
            score += 18
        } else if lower.contains("eng") || lower.contains(".en.") {
            score += 10
        }

        if let targetEp = episodeIndex, targetEp > 0,
           let entryEp = extractEpisodeNumber(from: effective)
        {
            score += (entryEp == targetEp) ? 60 : -40
        }

        if entry.data.count < 120 {
            score -= 20
        }
        return score
    }

    // MARK: - URL Validation & Strict SSRF Protection

    public static func validateDownloadUrl(_ raw: String, allowPrivateNetwork: Bool) throws -> URL {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host?.lowercased(),
              !host.isEmpty
        else {
            throw MarcoError.invalidFormat("仅支持有效的 http/https 字幕地址")
        }

        if !allowPrivateNetwork && isLoopbackOrPrivateHost(host) {
            throw MarcoError.unsupported("已拦截指向本地或内网地址的第三方字幕重定向")
        }
        return url
    }

    internal static func isSameOrigin(_ a: URL, _ b: URL) -> Bool {
        guard let sA = a.scheme?.lowercased(),
              let sB = b.scheme?.lowercased(),
              sA == sB,
              let hA = a.host?.lowercased(),
              let hB = b.host?.lowercased(),
              hA == hB
        else {
            return false
        }
        let pA = a.port ?? (sA == "https" ? 443 : 80)
        let pB = b.port ?? (sB == "https" ? 443 : 80)
        return pA == pB
    }

    private static func isRestrictedIPv4(_ addr: in_addr) -> Bool {
        let ip = UInt32(bigEndian: addr.s_addr)
        let a = (ip >> 24) & 0xFF
        let b = (ip >> 16) & 0xFF
        if a == 0 || a == 10 || a == 127 { return true }
        if a == 100 && (64...127).contains(b) { return true } // CGNAT /10
        if a == 169 && b == 254 { return true }              // Link-local /16
        if a == 172 && (16...31).contains(b) { return true } // RFC 1918 Class B /12
        if a == 192 && b == 168 { return true }              // RFC 1918 Class C /16
        if a >= 224 { return true }                          // Multicast / reserved / broadcast
        return false
    }

    private static func isLoopbackOrPrivateHost(_ rawHost: String) -> Bool {
        var host = rawHost
            .trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            .lowercased()
        // Strip IPv6 zone id (e.g. fe80::1%en0) and trailing DNS root dots (e.g. localhost.)
        if let pct = host.firstIndex(of: "%") {
            host = String(host[..<pct])
        }
        while host.hasSuffix(".") {
            host.removeLast()
        }
        guard !host.isEmpty else { return true }

        if host == "localhost"
            || host.hasSuffix(".localhost")
            || host.hasSuffix(".local")
            || host.hasSuffix(".internal")
        {
            return true
        }

        // Strict dotted-quad IPv4 + Darwin legacy forms (`2130706433`, `0x7f000001`, `0177.0.0.1`, `127.1`)
        var v4 = in_addr()
        if host.withCString({ inet_pton(AF_INET, $0, &v4) == 1 }) {
            return isRestrictedIPv4(v4)
        }
        if host.withCString({ inet_aton($0, &v4) != 0 }) {
            return isRestrictedIPv4(v4)
        }

        // Strict IPv6 parsing (does NOT match public hostnames starting with "fc" or "fd"!)
        var v6 = in6_addr()
        if host.withCString({ inet_pton(AF_INET6, $0, &v6) == 1 }) {
            let bytes: [UInt8] = withUnsafeBytes(of: &v6) { Array($0) }
            guard bytes.count == 16 else { return true }
            let isUnspecified = bytes.allSatisfy { $0 == 0 }
            let isLoopback = bytes[0..<15].allSatisfy { $0 == 0 } && bytes[15] == 1
            if isUnspecified || isLoopback { return true }
            // Unique local fc00::/7
            if (bytes[0] & 0xFE) == 0xFC { return true }
            // Link-local fe80::/10
            if bytes[0] == 0xFE && (bytes[1] & 0xC0) == 0x80 { return true }
            // Multicast ff00::/8
            if bytes[0] == 0xFF { return true }
            // IPv4-mapped IPv6 ::ffff:0:0/96
            let isV4Mapped = bytes[0..<10].allSatisfy { $0 == 0 }
                && bytes[10] == 0xFF && bytes[11] == 0xFF
            if isV4Mapped {
                let mappedRaw = (UInt32(bytes[12]) << 24)
                    | (UInt32(bytes[13]) << 16)
                    | (UInt32(bytes[14]) << 8)
                    | UInt32(bytes[15])
                let mapped = in_addr(s_addr: mappedRaw.bigEndian)
                return isRestrictedIPv4(mapped)
            }
            return false
        }

        return false
    }

    // MARK: - File Output & HTTP Helpers

    private func writeUtf8SubtitleFile(
        content: String,
        baseName: String,
        episodeIndex: Int?,
        fileExtension: String
    ) throws -> URL {
        let dir = outputDirectory
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("marco_online_subtitles", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let slug = Self.sanitizeFileStem(baseName)
        let epPart = episodeIndex.map { $0 > 0 ? "_e\(String(format: "%02d", $0))" : "" } ?? ""
        let token = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8).lowercased()
        let ext = Self.supportedSubtitleExtensions.contains(fileExtension.lowercased())
            ? fileExtension.lowercased()
            : "srt"
        let fileUrl = dir.appendingPathComponent("\(slug)\(epPart)_\(token).\(ext)", isDirectory: false)
        try Data(content.utf8).write(to: fileUrl, options: [.atomic])
        return fileUrl
    }

    private func performRequest(_ request: URLRequest, allowPrivateNetwork: Bool) async throws -> (Data, HTTPURLResponse) {
        if let fetcher = httpFetcher {
            return try await fetcher(request)
        }
        let targetSession: URLSession
        if let injected = injectedSession {
            targetSession = injected
        } else if allowPrivateNetwork, let custom = ownedCustomSession {
            targetSession = custom
        } else if let pub = ownedPublicSession {
            targetSession = pub
        } else {
            targetSession = URLSession.shared
        }
        let (data, response) = try await targetSession.marcoData(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw MarcoError.networkFailure("字幕接口未返回有效的 HTTP 响应")
        }
        return (data, http)
    }

    private func sanitizeMessage(_ raw: String, secrets: [String]) -> String {
        var cleaned = AiService.redactSecret(raw)
        for secret in secrets where secret.count >= 4 {
            cleaned = cleaned.replacingOccurrences(of: secret, with: "***")
        }
        return cleaned
    }

    // MARK: - Scoring, Encoding & Parsing Utilities

    private static func scoreCandidate(
        title: String,
        language: String,
        format: String,
        query: String,
        episodeIndex: Int?,
        voteScore: Double
    ) -> Double {
        var score = 0.20
        let combined = "\(title) \(language)".lowercased()
        if combined.contains("双语") || combined.contains("简英") || combined.contains("中英")
            || combined.contains("bilingual") || combined.contains("zh-cn") || combined.contains("chs")
            || combined.contains("简体")
        {
            score += 0.35
        } else if combined.contains("cht") || combined.contains("繁体") || combined.contains("zh-tw") {
            score += 0.28
        } else if combined.contains("zh") || combined.contains("中") {
            score += 0.24
        } else if combined.contains("en") {
            score += 0.14
        }

        switch format.lowercased() {
        case "ass", "ssa": score += 0.14
        case "srt": score += 0.11
        case "vtt": score += 0.09
        case "zip": score += 0.07
        default: break
        }

        let targetKey = CanonicalTitleCleaner.normalizeIdentityKey(query)
        let titleKey = CanonicalTitleCleaner.normalizeIdentityKey(title)
        if !targetKey.isEmpty && !titleKey.isEmpty && (titleKey.contains(targetKey) || targetKey.contains(titleKey)) {
            score += 0.14
        }
        if let targetEp = episodeIndex, targetEp > 0,
           let candEp = extractEpisodeNumber(from: title),
           candEp == targetEp
        {
            score += 0.12
        }
        if voteScore > 0 {
            score += min(0.05, voteScore * 0.005)
        }
        return min(max(score, 0.0), 1.0)
    }

    private static func isGzipData(_ data: Data) -> Bool {
        guard data.count >= 3 else { return false }
        let start = data.startIndex
        return data[start] == 0x1F
            && data[data.index(start, offsetBy: 1)] == 0x8B
            && data[data.index(start, offsetBy: 2)] == 0x08
    }

    private static func detectEncodingLabel(_ data: Data) -> String {
        let bytes = [UInt8](data)
        if bytes.count >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF { return "UTF-8-BOM" }
        if bytes.count >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE { return "UTF-16LE" }
        if bytes.count >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF { return "UTF-16BE" }

        if let strictUtf8 = String(data: data, encoding: .utf8), !strictUtf8.contains("\u{FFFD}") {
            return "UTF-8"
        }

        let gb18030 = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
            )
        )
        let big5Hkscs = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.big5_HKSCS_1999.rawValue)
            )
        )
        let eucKr = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.EUC_KR.rawValue)
            )
        )

        let decodedByCodec = SubtitleDocumentCodec.decodeSubtitleData(data)
        let probes: [(String, String.Encoding)] = [
            ("GB18030", gb18030),
            ("Big5", big5Hkscs),
            ("Shift-JIS", .shiftJIS),
            ("EUC-KR", eucKr),
            ("Windows-1252", .windowsCP1252),
            ("ISO-8859-1", .isoLatin1),
        ]
        for (label, enc) in probes {
            if let s = String(data: data, encoding: enc),
               !s.contains("\u{FFFD}"),
               s == decodedByCodec || "\u{FEFF}" + decodedByCodec == s
            {
                return label
            }
        }
        return "UTF-8"
    }

    private static func inferSubtitleFormat(fileName: String, text: String) -> String {
        let ext = fileExtensionLower(from: fileName)
        if supportedSubtitleExtensions.contains(ext) {
            return ext
        }
        if text.contains("[Script Info]") || text.contains("[Events]") || text.contains("Dialogue:") {
            return "ass"
        }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased().hasPrefix("WEBVTT") {
            return "vtt"
        }
        return "srt"
    }

    private static func extractAssrtLanguage(from raw: Any?) -> String {
        if let dict = raw as? [String: Any] {
            let desc = cleanText(dict["desc"])
            if !desc.isEmpty { return desc }
        }
        return cleanText(raw)
    }

    private static func extractEpisodeNumber(from text: String) -> Int? {
        guard !text.isEmpty else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        if let m = sxeRegex.firstMatch(in: text, range: range),
           let r = Range(m.range(at: 2), in: text)
        {
            return Int(text[r])
        }
        if let m = zhEpRegex.firstMatch(in: text, range: range),
           let r = Range(m.range(at: 1), in: text)
        {
            return Int(text[r])
        }
        if let m = epTokenRegex.firstMatch(in: text, range: range),
           let r = Range(m.range(at: 1), in: text)
        {
            return Int(text[r])
        }
        return nil
    }

    private static func fileExtensionLower(from name: String) -> String {
        let clean = name.components(separatedBy: "?").first ?? name
        let last = (clean as NSString).lastPathComponent
        guard let dot = last.lastIndex(of: "."), dot < last.index(before: last.endIndex) else {
            return ""
        }
        return String(last[last.index(after: dot)...]).lowercased()
    }

    private static func sanitizeFileStem(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_-"))
        var out = ""
        for scalar in raw.unicodeScalars {
            if allowed.contains(scalar) || (scalar.value >= 0x4E00 && scalar.value <= 0x9FFF) {
                out.unicodeScalars.append(scalar)
            } else {
                out.append("_")
            }
            if out.count >= 40 { break }
        }
        let trimmed = out.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        return trimmed.isEmpty ? "marco_online_sub" : trimmed
    }

    private static func cleanText(_ any: Any?) -> String {
        guard let any = any, !(any is NSNull) else { return "" }
        if let s = any as? String { return s.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let n = any as? NSNumber {
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return "" }
            return n.stringValue
        }
        return ""
    }

    private static func parseIntValue(_ any: Any?) -> Int? {
        guard let any = any, !(any is NSNull) else { return nil }
        if let n = any as? NSNumber {
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return nil }
            return n.intValue
        }
        if let s = any as? String { return Int(s.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return nil
    }

    private static func parseDoubleValue(_ any: Any?) -> Double? {
        guard let any = any, !(any is NSNull) else { return nil }
        if let n = any as? NSNumber {
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return nil }
            return n.doubleValue
        }
        if let s = any as? String { return Double(s.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return nil
    }

    private static func firstNonEmpty(_ values: String...) -> String {
        for v in values {
            let trimmed = v.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return ""
    }
}
