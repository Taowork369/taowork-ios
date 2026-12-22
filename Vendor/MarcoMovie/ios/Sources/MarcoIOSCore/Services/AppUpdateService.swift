// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only

import CoreFoundation
import CryptoKit
import Foundation

public enum UpdateVersionRelation: Equatable, Sendable {
    case updateAvailable
    case upToDate
    case aheadOfChannel
}

/// Real-time byte progress emitted while downloading a verified `.ipa` update package.
public struct UpdateDownloadProgress: Equatable, Sendable {
    public let bytesWritten: Int64
    public let totalBytesExpected: Int64
    public let isVerifyingSha256: Bool
    public let retryAttempt: Int
    public let maxRetries: Int

    public init(
        bytesWritten: Int64,
        totalBytesExpected: Int64,
        isVerifyingSha256: Bool = false,
        retryAttempt: Int = 0,
        maxRetries: Int = 0
    ) {
        self.bytesWritten = max(0, bytesWritten)
        self.totalBytesExpected = totalBytesExpected
        self.isVerifyingSha256 = isVerifyingSha256
        self.retryAttempt = max(0, retryAttempt)
        self.maxRetries = max(0, maxRetries)
    }

    public var fractionCompleted: Double? {
        guard totalBytesExpected > 0 else { return nil }
        return min(max(Double(bytesWritten) / Double(totalBytesExpected), 0.0), 1.0)
    }
}

/// Checks Marco Movie iOS update feeds (mirror-first `marcotv.wlj9919.top/movie/updates/ios-ota.json`
/// with automatic GitHub Releases fallback), routes iOS 14 (`-ios14-unsigned.ipa`) vs iOS 15+
/// (`-ios-unsigned.ipa`), verifies optional Ed25519 manifest signatures and mandatory SHA-256 IPA
/// digests against trusted release hosts, supports resumable HTTP Range downloads with stall
/// recovery, summarizes verbose release notes for the update card, and constructs
/// `apple-magnifier://install?url=...` TrollStore URLs.
public final class AppUpdateService: @unchecked Sendable {
    public static let mirrorManifestUrl = "https://marcotv.wlj9919.top/movie/updates/ios-ota.json"
    public static let githubReleasesUrl = "https://api.github.com/repos/Pilipala9919/MarcoMovie/releases?per_page=30"
    public static let githubReleasesFullUrl = "https://api.github.com/repos/Pilipala9919/MarcoMovie/releases?per_page=100"
    public static let officialDownloadPageUrl = "https://marcotv.wlj9919.top/movie/"
    public static let defaultManifestUrl = mirrorManifestUrl

    private let session: URLSession
    private let manifestUrl: String
    private let fallbackReleasesUrl: String?

    public init(
        manifestUrl: String = AppUpdateService.defaultManifestUrl,
        fallbackReleasesUrl: String? = AppUpdateService.githubReleasesUrl,
        session: URLSession? = nil
    ) {
        self.manifestUrl = manifestUrl
        self.fallbackReleasesUrl = fallbackReleasesUrl
        if let session = session {
            self.session = session
        } else {
            let cfg = URLSessionConfiguration.ephemeral
            cfg.timeoutIntervalForRequest = 20
            cfg.timeoutIntervalForResource = 60
            cfg.httpShouldSetCookies = false
            self.session = URLSession(configuration: cfg)
        }
    }

    // MARK: - iOS 14 vs iOS 15+ Routing & Trusted Hosts

    public static func prefersIos14CompatPackage(
        osMajorVersion: Int = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
    ) -> Bool {
        #if os(iOS)
        return osMajorVersion > 0 && osMajorVersion < 15
        #else
        return osMajorVersion > 0 && osMajorVersion < 15
        #endif
    }

    public static func expectedIosAssetNames(version: String, preferIos14: Bool) -> [String] {
        let cleanVer = stripLeadingV(version)
        if preferIos14 {
            return ["MarcoMovie-\(cleanVer)-ios14-unsigned.ipa"]
        }
        return [
            "MarcoMovie-\(cleanVer)-ios-unsigned.ipa",
            "MarcoMovie-\(cleanVer)-ios-iphone-ipad-unsigned.ipa",
        ]
    }

    /// Strictly allows official Marco Movie release package hosts over HTTPS without userinfo or fragments.
    public static func isTrustedAssetUrl(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "https",
              url.user == nil, url.password == nil,
              url.fragment == nil,
              (url.port == nil || url.port == 443),
              let host = url.host?.lowercased()
        else {
            return false
        }
        if host == "github.com" && url.path.hasPrefix("/Pilipala9919/MarcoMovie/releases/download/") {
            return true
        }
        if host == "marcotv.wlj9919.top" && url.path.hasPrefix("/movie/") {
            return true
        }
        return false
    }

    /// Builds a TrollStore install URL (`apple-magnifier://install?url=...`) for a trusted remote
    /// HTTPS IPA asset or a locally SHA-256-verified `file://` IPA package.
    public static func trollStoreInstallUrl(for ipaUrl: URL) throws -> URL {
        let scheme = ipaUrl.scheme?.lowercased() ?? ""
        if scheme == "file" {
            guard ipaUrl.pathExtension.lowercased() == "ipa" else {
                throw MarcoError.invalidFormat("本地安装文件必须是 .ipa 格式")
            }
        } else {
            guard isTrustedAssetUrl(ipaUrl) else {
                throw MarcoError.invalidFormat("更新包地址不在可信发布域名白名单内")
            }
        }
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#:/")
        let encoded = ipaUrl.absoluteString.addingPercentEncoding(withAllowedCharacters: allowed) ?? ipaUrl.absoluteString
        guard let out = URL(string: "apple-magnifier://install?url=\(encoded)") else {
            throw MarcoError.invalidFormat("无法构造 TrollStore 安装链接")
        }
        return out
    }

    // MARK: - Concise Release Notes Summary

    /// Condenses verbose Markdown release notes (headings, nested technical sub-bullets,
    /// verification paragraphs, download instructions, and SHA-256 tables) into a short,
    /// high-signal 2-4 line plain-text summary suitable for the iOS Software Update card.
    public static func summarizeReleaseNotes(
        _ rawNotes: String,
        maxItems: Int = 4,
        maxLineLength: Int = 46
    ) -> String {
        let trimmed = rawNotes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, maxItems > 0 else { return "" }

        let skipSectionKeywords = [
            "下载", "验证范围", "验证记录", "云端双包", "云端构建", "自动化验证",
            "测试记录", "构建记录", "安装指引", "资产校验", "安装包 sha-256",
            "文件校验", "包信息", "sha-256", "checksum", "artifact", "apple silicon",
        ]
        let skipLinePrefixes = [
            "发布日期：", "发布日期:", "应用版本", "版本代码", "构建号", "构建提交",
            "最低系统要求", "已知边界", "已知限制", "platform:", "commit:",
            "在配备", "sideloadly", "playcover", "github actions", "未签名 ipa",
            "通过公共内容守卫", "对应源码包", "ios 15.0 及以上", "ios 14 选择",
        ]

        var skipSection = false
        var primaryItems: [String] = []
        var secondaryItems: [String] = []
        var paragraphItems: [String] = []

        for rawLine in trimmed.components(separatedBy: .newlines) {
            let trimmedLine = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmedLine.isEmpty { continue }

            // Skip Markdown tables, horizontal rules, and blockquotes (release metadata footnotes).
            if trimmedLine.hasPrefix("|") || trimmedLine.hasPrefix(">") {
                continue
            }
            if trimmedLine.allSatisfy({ $0 == "-" || $0 == "*" || $0 == "_" || $0 == "=" || $0 == " " }),
               trimmedLine.count >= 3
            {
                continue
            }

            // Detect Markdown headings (# ...).
            if let headingText = extractMarkdownHeading(trimmedLine) {
                let plainHeading = stripMarkdownFormatting(headingText).lowercased()
                if trimmedLine.hasPrefix("# ") || plainHeading.hasPrefix("marco movie") {
                    skipSection = false
                    continue
                }
                skipSection = skipSectionKeywords.contains { plainHeading.contains($0) }
                continue
            }

            if skipSection { continue }

            let leadingIndent = countLeadingSpaces(rawLine)
            let bulletContent = extractBulletContent(trimmedLine)
            let rawContent = bulletContent ?? trimmedLine

            let plain = cleanSummaryLine(rawContent)
            guard !plain.isEmpty else { continue }

            let lowerPlain = plain.lowercased()
            if skipLinePrefixes.contains(where: { lowerPlain.hasPrefix($0) }) {
                continue
            }
            if lowerPlain.contains("sha-256")
                || lowerPlain.contains("sha256:")
                || lowerPlain.contains("http://")
                || lowerPlain.contains("https://")
                || containsSha256HexToken(lowerPlain)
            {
                continue
            }
            if plain.hasPrefix("仅包含") && plain.contains("独立") {
                continue
            }

            let condensed = condenseSummaryLine(plain, maxLength: maxLineLength)
            guard !condensed.isEmpty else { continue }

            if bulletContent != nil {
                if leadingIndent < 2 {
                    primaryItems.append(condensed)
                } else {
                    secondaryItems.append(condensed)
                }
            } else {
                paragraphItems.append(condensed)
            }
        }

        let orderedPool: [String]
        if !primaryItems.isEmpty {
            orderedPool = primaryItems
        } else if !secondaryItems.isEmpty {
            orderedPool = secondaryItems
        } else {
            orderedPool = paragraphItems
        }

        var uniqueItems: [String] = []
        var seen = Set<String>()
        for item in orderedPool {
            let norm = item
                .lowercased()
                .filter { !$0.isWhitespace && !$0.isPunctuation }
            guard !norm.isEmpty, !seen.contains(norm) else { continue }
            seen.insert(norm)
            uniqueItems.append(item)
            if uniqueItems.count >= maxItems { break }
        }

        if uniqueItems.isEmpty {
            let fallback = condenseSummaryLine(cleanSummaryLine(trimmed), maxLength: maxLineLength)
            return fallback
        }
        if uniqueItems.count == 1 {
            return uniqueItems[0]
        }
        return uniqueItems.map { "• \($0)" }.joined(separator: "\n")
    }

    // MARK: - Optional Ed25519 Manifest Signature Verification

    public static func extractSignedPayload(_ body: [String: Any]) -> [String: Any]? {
        if body["payload"] != nil {
            guard let rawPayload = body["payload"] as? [String: Any] else { return nil }
            for key in body.keys where key != "payload" && key != "signature" && key != "sig" {
                return nil
            }
            return rawPayload
        }
        var copy = body
        copy.removeValue(forKey: "signature")
        copy.removeValue(forKey: "sig")
        return copy
    }

    public static func canonicalizeJson(_ value: Any) -> String {
        if let dict = value as? [String: Any] {
            let sortedKeys = dict.keys.sorted()
            let parts = sortedKeys.map { key -> String in
                "\(jsonStringLiteral(key)):\(canonicalizeJson(dict[key] ?? NSNull()))"
            }
            return "{\(parts.joined(separator: ","))}"
        }
        if let arr = value as? [Any] {
            return "[\(arr.map { canonicalizeJson($0) }.joined(separator: ","))]"
        }
        if let str = value as? String {
            return jsonStringLiteral(str)
        }
        if let num = value as? NSNumber {
            if CFGetTypeID(num) == CFBooleanGetTypeID() {
                return num.boolValue ? "true" : "false"
            }
            return num.stringValue
        }
        if value is NSNull {
            return "null"
        }
        return jsonStringLiteral(String(describing: value))
    }

    public static func verifyManifestSignature(
        _ body: [String: Any],
        publicKeyHex: String
    ) -> Bool {
        let hex = publicKeyHex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard hex.count == 64,
              let pubBytes = decodeHex(hex),
              pubBytes.count == 32,
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: pubBytes),
              let rawSig = (body["signature"] ?? body["sig"]) as? String,
              let sigBytes = Data(base64Encoded: rawSig.trimmingCharacters(in: .whitespacesAndNewlines)),
              sigBytes.count == 64,
              let payload = extractSignedPayload(body)
        else {
            return false
        }
        let canonical = canonicalizeJson(payload)
        return publicKey.isValidSignature(sigBytes, for: Data(canonical.utf8))
    }

    // MARK: - Check & Resumable Download

    public func checkForUpdate(
        currentVersion: String,
        currentBuild: Int = 0
    ) async throws -> (relation: UpdateVersionRelation, release: AppUpdateRelease) {
        try await checkForUpdate(
            currentVersion: currentVersion,
            currentBuild: currentBuild,
            preferIos14: nil,
            publicKeyHex: nil
        )
    }

    public func checkForUpdate(
        currentVersion: String,
        currentBuild: Int = 0,
        preferIos14: Bool?,
        publicKeyHex: String? = nil
    ) async throws -> (relation: UpdateVersionRelation, release: AppUpdateRelease) {
        let useIos14 = preferIos14 ?? Self.prefersIos14CompatPackage()
        var candidates: [(url: String, isGithub: Bool, timeout: TimeInterval)] = [
            (manifestUrl, manifestUrl.contains("api.github.com"), manifestUrl.contains("api.github.com") ? 22 : 15),
        ]
        if let fb = fallbackReleasesUrl, !fb.isEmpty, fb != manifestUrl {
            let isGh = fb.contains("api.github.com")
            candidates.append((fb, isGh, isGh ? 22 : 15))
            if fb == Self.githubReleasesUrl {
                candidates.append((Self.githubReleasesFullUrl, true, 28))
            }
        }

        var lastError: Error = MarcoError.networkFailure("暂时无法检查更新，请稍后重试")
        var mirrorFallback: (relation: UpdateVersionRelation, release: AppUpdateRelease)?
        for candidate in candidates {
            try Task.checkCancellation()
            guard let url = URL(string: candidate.url) else {
                lastError = MarcoError.invalidFormat("更新清单地址无效")
                continue
            }
            let effectiveTimeout = mirrorFallback != nil ? min(candidate.timeout, 10.0) : candidate.timeout
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: effectiveTimeout)
            req.httpMethod = "GET"
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue("MarcoMovie-Updater", forHTTPHeaderField: "User-Agent")
            req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")

            do {
                let (data, resp) = try await session.marcoData(for: req)
                if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    lastError = MarcoError.networkFailure("检查更新失败 (HTTP \(http.statusCode))")
                    continue
                }
                let release: AppUpdateRelease
                if candidate.isGithub {
                    release = try Self.parseGithubReleasesJson(data, preferIos14: useIos14)
                } else {
                    release = try Self.parseReleaseJson(data, preferIos14: useIos14, publicKeyHex: publicKeyHex)
                }
                let relation = Self.compareVersion(
                    currentVersion: currentVersion,
                    currentBuild: currentBuild,
                    remoteVersion: release.version,
                    remoteBuild: release.buildNumber
                )
                if !candidate.isGithub && relation != .updateAvailable {
                    // Mirror may lag behind GitHub Releases right after a new release; retain as fallback
                    // and still probe GitHub Releases so users immediately see newly published builds.
                    if let existing = mirrorFallback {
                        let cmp = Self.compareVersion(
                            currentVersion: existing.release.version,
                            currentBuild: existing.release.buildNumber,
                            remoteVersion: release.version,
                            remoteBuild: release.buildNumber
                        )
                        if cmp == .updateAvailable {
                            mirrorFallback = (relation, release)
                        }
                    } else {
                        mirrorFallback = (relation, release)
                    }
                    continue
                }
                if let existing = mirrorFallback {
                    let cmp = Self.compareVersion(
                        currentVersion: existing.release.version,
                        currentBuild: existing.release.buildNumber,
                        remoteVersion: release.version,
                        remoteBuild: release.buildNumber
                    )
                    if cmp == .updateAvailable {
                        return (relation, release)
                    }
                    return existing
                }
                return (relation, release)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
            }
        }
        if let fallback = mirrorFallback {
            return fallback
        }
        throw lastError
    }

    /// Returns the number of already-downloaded bytes preserved in the deterministic `.part`
    /// resume file for `release` inside `destinationDirectory`, or `0` if none exists.
    public static func partialDownloadBytes(
        for release: AppUpdateRelease,
        in destinationDirectory: URL,
        preferIos14: Bool? = nil
    ) -> Int64 {
        let expectedSha = release.sha256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard expectedSha.count == 64 else { return 0 }
        let isIos14 = preferIos14 ?? release.downloadUrl.hasSuffix("-ios14-unsigned.ipa")
        let fileName = expectedIosAssetNames(version: release.version, preferIos14: isIos14).first
            ?? "MarcoMovie-\(stripLeadingV(release.version))-ios-unsigned.ipa"
        let partUrl = deterministicPartUrl(in: destinationDirectory, fileName: fileName, expectedSha: expectedSha)
        guard FileManager.default.fileExists(atPath: partUrl.path),
              let size = (try? FileManager.default.attributesOfItem(atPath: partUrl.path)[.size] as? NSNumber)?.int64Value
        else {
            return 0
        }
        return max(0, size)
    }

    /// Downloads the release IPA directly to a persistent resumable `.part` file with automatic
    /// HTTP `Range` resume, stall watchdog, and fresh-session retries on timeout/connection loss,
    /// verifies SHA-256 in 256 KiB streaming chunks against `release.sha256` (zero full-IPA RAM
    /// spike), and atomically exposes the verified IPA under `destinationDirectory`.
    public func downloadVerifiedIpa(
        release: AppUpdateRelease,
        destinationDirectory: URL,
        preferIos14: Bool? = nil,
        onProgress: (@Sendable (UpdateDownloadProgress) -> Void)? = nil
    ) async throws -> URL {
        try await downloadVerifiedIpa(
            release: release,
            destinationDirectory: destinationDirectory,
            preferIos14: preferIos14,
            maxRetries: 6,
            requestTimeoutSeconds: 35,
            stallTimeoutSeconds: 25,
            retryBaseDelaySeconds: 1.0,
            onProgress: onProgress
        )
    }

    public func downloadVerifiedIpa(
        release: AppUpdateRelease,
        destinationDirectory: URL,
        preferIos14: Bool? = nil,
        maxRetries: Int,
        requestTimeoutSeconds: TimeInterval,
        stallTimeoutSeconds: TimeInterval,
        retryBaseDelaySeconds: TimeInterval,
        onProgress: (@Sendable (UpdateDownloadProgress) -> Void)? = nil
    ) async throws -> URL {
        let candidateUrls = Self.candidateDownloadUrls(for: release, preferIos14: preferIos14)
        guard !candidateUrls.isEmpty else {
            throw MarcoError.invalidFormat("缺少可信的 iOS 更新包下载地址")
        }
        let expectedSha = release.sha256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard expectedSha.count == 64 else {
            throw MarcoError.invalidFormat("更新清单缺少有效的 SHA-256 校验摘要")
        }
        let isIos14 = preferIos14 ?? release.downloadUrl.hasSuffix("-ios14-unsigned.ipa")
        let fileName = Self.expectedIosAssetNames(version: release.version, preferIos14: isIos14).first
            ?? "MarcoMovie-\(Self.stripLeadingV(release.version))-ios-unsigned.ipa"

        let fm = FileManager.default
        try fm.createDirectory(at: destinationDirectory, withIntermediateDirectories: true)
        let finalUrl = destinationDirectory.appendingPathComponent(fileName)
        let partUrl = Self.deterministicPartUrl(in: destinationDirectory, fileName: fileName, expectedSha: expectedSha)

        if fm.fileExists(atPath: finalUrl.path),
           (try? Self.verifySha256(fileUrl: finalUrl, expectedHex: expectedSha)) == true
        {
            try? fm.removeItem(at: partUrl)
            let fileSize = (try? fm.attributesOfItem(atPath: finalUrl.path)[.size] as? NSNumber)?.int64Value ?? 1
            onProgress?(UpdateDownloadProgress(bytesWritten: fileSize, totalBytesExpected: fileSize, isVerifyingSha256: false))
            return finalUrl
        }

        // Remove stale `.part` files belonging to older versions/hashes so disk stays clean.
        Self.cleanupStalePartFiles(in: destinationDirectory, keepingFileName: partUrl.lastPathComponent)

        // If a previous interrupted download actually finished writing all bytes right before moving,
        // verify it immediately and avoid re-downloading.
        let initialPartSize = Self.fileByteSize(at: partUrl)
        if initialPartSize > 0,
           (try? Self.verifySha256(fileUrl: partUrl, expectedHex: expectedSha)) == true
        {
            if fm.fileExists(atPath: finalUrl.path) {
                try? fm.removeItem(at: finalUrl)
            }
            try fm.moveItem(at: partUrl, to: finalUrl)
            onProgress?(UpdateDownloadProgress(bytesWritten: initialPartSize, totalBytesExpected: initialPartSize, isVerifyingSha256: false))
            return finalUrl
        }

        let safeMaxRetries = max(0, maxRetries)
        let maxTotalSegments = max(12, safeMaxRetries * 4)
        var didSelfHealCorruptPart = false
        var lastError: Error = URLError(.timedOut)

        for (urlIndex, targetUrl) in candidateUrls.enumerated() {
            var consecutiveNoProgress = 0
            var totalSegments = 0
            var knownTotalBytes: Int64 = -1
            var resumedFromPreExistingPart = Self.fileByteSize(at: partUrl) > 0
            var shouldTrySameHostAlias = false

            segmentLoop: while totalSegments < maxTotalSegments {
                try Task.checkCancellation()
                totalSegments += 1

                let existingBytes = Self.fileByteSize(at: partUrl)
                if existingBytes > 0 {
                    resumedFromPreExistingPart = true
                }

                // Copy `session.configuration` so injected `URLProtocol` mocks in tests work
                // while real iOS builds get a brand-new `URLSession` & fresh TCP/TLS socket
                // on every retry attempt (never reusing a wedged HTTP/2 connection).
                let dlCfg = session.configuration
                dlCfg.timeoutIntervalForRequest = max(0.2, requestTimeoutSeconds)
                dlCfg.timeoutIntervalForResource = 1800
                dlCfg.httpShouldSetCookies = false
                dlCfg.waitsForConnectivity = true
                dlCfg.allowsCellularAccess = true
                dlCfg.allowsExpensiveNetworkAccess = true
                dlCfg.allowsConstrainedNetworkAccess = true
                dlCfg.httpMaximumConnectionsPerHost = 2

                let outcome: SegmentDownloadOutcome
                do {
                    outcome = try await Self.downloadResumableSegment(
                        url: targetUrl,
                        partUrl: partUrl,
                        existingBytes: existingBytes,
                        configuration: dlCfg,
                        requestTimeout: max(0.2, requestTimeoutSeconds),
                        stallTimeout: max(0.2, stallTimeoutSeconds),
                        onProgress: onProgress
                    )
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    lastError = error
                    break segmentLoop
                }

                try Task.checkCancellation()

                switch outcome {
                case .completed(let bytesWritten, let totalBytes):
                    if totalBytes > 0 {
                        knownTotalBytes = totalBytes
                    }
                    let stagedSize = max(bytesWritten, Self.fileByteSize(at: partUrl))
                    onProgress?(
                        UpdateDownloadProgress(
                            bytesWritten: stagedSize,
                            totalBytesExpected: max(stagedSize, knownTotalBytes),
                            isVerifyingSha256: true
                        )
                    )
                    if try Self.verifySha256(fileUrl: partUrl, expectedHex: expectedSha) {
                        if fm.fileExists(atPath: finalUrl.path) {
                            try? fm.removeItem(at: finalUrl)
                        }
                        try fm.moveItem(at: partUrl, to: finalUrl)
                        return finalUrl
                    }

                    // Self-heal once if a stale/corrupted partial file caused the SHA-256 mismatch.
                    try? fm.removeItem(at: partUrl)
                    if resumedFromPreExistingPart && !didSelfHealCorruptPart {
                        didSelfHealCorruptPart = true
                        resumedFromPreExistingPart = false
                        consecutiveNoProgress = 0
                        continue segmentLoop
                    }
                    throw MarcoError.invalidFormat("更新包 SHA-256 完整性校验失败，已自动丢弃")

                case .rangeNotSatisfiable:
                    let stagedSize = Self.fileByteSize(at: partUrl)
                    if stagedSize > 0,
                       (try? Self.verifySha256(fileUrl: partUrl, expectedHex: expectedSha)) == true
                    {
                        if fm.fileExists(atPath: finalUrl.path) {
                            try? fm.removeItem(at: finalUrl)
                        }
                        try fm.moveItem(at: partUrl, to: finalUrl)
                        onProgress?(UpdateDownloadProgress(bytesWritten: stagedSize, totalBytesExpected: stagedSize, isVerifyingSha256: false))
                        return finalUrl
                    }
                    try? fm.removeItem(at: partUrl)
                    resumedFromPreExistingPart = false
                    consecutiveNoProgress += 1
                    if consecutiveNoProgress > safeMaxRetries {
                        lastError = MarcoError.networkFailure("更新包断点续传范围无效 (HTTP 416)")
                        break segmentLoop
                    }
                    continue segmentLoop

                case .restartFromZero:
                    try? fm.removeItem(at: partUrl)
                    resumedFromPreExistingPart = false
                    consecutiveNoProgress += 1
                    if consecutiveNoProgress > safeMaxRetries {
                        lastError = MarcoError.networkFailure("更新包断点续传响应偏移不一致")
                        break segmentLoop
                    }
                    continue segmentLoop

                case .retryableFailure(let bytesWritten, let totalBytes, let bytesAdded, let error):
                    if totalBytes > 0 {
                        knownTotalBytes = totalBytes
                    }
                    lastError = error
                    let progressThreshold: Int64 = (knownTotalBytes > 0 && knownTotalBytes < 256 * 1024) ? 1 : 64 * 1024
                    if bytesAdded >= progressThreshold {
                        consecutiveNoProgress = 0
                    } else {
                        consecutiveNoProgress += 1
                    }
                    let hasMoreRetries = consecutiveNoProgress <= safeMaxRetries && totalSegments < maxTotalSegments
                    guard hasMoreRetries else {
                        break segmentLoop
                    }
                    let shownAttempt = max(1, min(consecutiveNoProgress == 0 ? 1 : consecutiveNoProgress, max(1, safeMaxRetries)))
                    onProgress?(
                        UpdateDownloadProgress(
                            bytesWritten: max(bytesWritten, Self.fileByteSize(at: partUrl)),
                            totalBytesExpected: knownTotalBytes,
                            isVerifyingSha256: false,
                            retryAttempt: shownAttempt,
                            maxRetries: max(1, safeMaxRetries)
                        )
                    )
                    let delaySeconds = min(retryBaseDelaySeconds * Double(max(1, consecutiveNoProgress)), 5.0)
                    if delaySeconds > 0 {
                        try await Task.sleep(nanoseconds: UInt64(delaySeconds * 1_000_000_000))
                    }
                    continue segmentLoop

                case .nonRetryableFailure(let statusCode, let error):
                    lastError = error
                    // If a secondary mirror/alias URL is available and this URL returned 404/410,
                    // continue to the next trusted candidate URL.
                    if urlIndex + 1 < candidateUrls.count && (statusCode == 404 || statusCode == 410) {
                        shouldTrySameHostAlias = true
                        break segmentLoop
                    }
                    throw error
                }
            }

            if urlIndex + 1 < candidateUrls.count {
                let nextHost = candidateUrls[urlIndex + 1].host?.lowercased()
                let currentHost = targetUrl.host?.lowercased()
                if nextHost == currentHost && !shouldTrySameHostAlias {
                    break
                }
            }
        }

        throw lastError
    }

    private enum SegmentDownloadOutcome: Sendable {
        case completed(bytesWritten: Int64, totalBytes: Int64)
        case rangeNotSatisfiable
        case restartFromZero
        case retryableFailure(bytesWritten: Int64, totalBytes: Int64, bytesAdded: Int64, error: Error)
        case nonRetryableFailure(statusCode: Int?, error: Error)
    }

    private final class IpaDownloadDelegateBridge: NSObject, URLSessionDataDelegate, URLSessionDownloadDelegate, @unchecked Sendable {
        private let lock = NSLock()
        private let partUrl: URL
        private let existingBytes: Int64
        private let requestRangeHeader: String?
        private let requestTimeout: TimeInterval
        private let stallTimeout: TimeInterval
        private let onProgress: (@Sendable (UpdateDownloadProgress) -> Void)?

        private var dataTask: URLSessionDataTask?
        private var continuation: CheckedContinuation<SegmentDownloadOutcome, Error>?
        private var fileHandle: FileHandle?
        private var watchdogTimer: DispatchSourceTimer?

        private var receivedBytes: Int64
        private var bytesAddedInSegment: Int64 = 0
        private var totalBytes: Int64 = -1
        private var didReceiveResponseHeaders = false
        private var lastActivityUptime: TimeInterval = ProcessInfo.processInfo.systemUptime
        private var lastProgressEmitUptime: TimeInterval = 0

        private var received416 = false
        private var needsRestartFromZero = false
        private var httpStatusCode: Int?
        private var responseError: Error?
        private var timedOutByWatchdog = false
        private var cancelledByCaller = false
        private var resumed = false

        init(
            partUrl: URL,
            existingBytes: Int64,
            requestTimeout: TimeInterval,
            stallTimeout: TimeInterval,
            onProgress: (@Sendable (UpdateDownloadProgress) -> Void)?
        ) {
            self.partUrl = partUrl
            self.existingBytes = max(0, existingBytes)
            self.receivedBytes = max(0, existingBytes)
            self.requestRangeHeader = existingBytes > 0 ? "bytes=\(existingBytes)-" : nil
            self.requestTimeout = requestTimeout
            self.stallTimeout = stallTimeout
            self.onProgress = onProgress
            super.init()
        }

        func start(
            task: URLSessionDataTask,
            continuation: CheckedContinuation<SegmentDownloadOutcome, Error>
        ) {
            lock.lock()
            self.dataTask = task
            self.continuation = continuation
            self.lastActivityUptime = ProcessInfo.processInfo.systemUptime
            let shouldCancel = cancelledByCaller
            lock.unlock()

            if shouldCancel {
                task.cancel()
                return
            }
            installWatchdog()
            task.resume()
        }

        func cancel() {
            lock.lock()
            cancelledByCaller = true
            let active = dataTask
            let timer = watchdogTimer
            watchdogTimer = nil
            lock.unlock()
            timer?.cancel()
            active?.cancel()
        }

        private func installWatchdog() {
            let interval = min(2.0, max(0.05, min(requestTimeout, stallTimeout) / 4.0))
            let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
            let intervalMs = max(50, Int(interval * 1000))
            timer.schedule(
                deadline: .now() + .milliseconds(intervalMs),
                repeating: .milliseconds(intervalMs)
            )
            timer.setEventHandler { [weak self] in
                guard let self = self else { return }
                let taskToCancel: URLSessionDataTask?
                self.lock.lock()
                if self.resumed || self.cancelledByCaller {
                    let t = self.watchdogTimer
                    self.watchdogTimer = nil
                    self.lock.unlock()
                    t?.cancel()
                    return
                }
                let elapsed = ProcessInfo.processInfo.systemUptime - self.lastActivityUptime
                let limit = self.didReceiveResponseHeaders ? self.stallTimeout : self.requestTimeout
                if elapsed >= limit {
                    self.timedOutByWatchdog = true
                    taskToCancel = self.dataTask
                    let t = self.watchdogTimer
                    self.watchdogTimer = nil
                    self.lock.unlock()
                    t?.cancel()
                    taskToCancel?.cancel()
                } else {
                    self.lock.unlock()
                }
            }
            lock.lock()
            if resumed || cancelledByCaller {
                lock.unlock()
                timer.cancel()
                return
            }
            watchdogTimer = timer
            lock.unlock()
            timer.resume()
        }

        private func finish(with result: Result<SegmentDownloadOutcome, Error>) {
            lock.lock()
            let timer = watchdogTimer
            watchdogTimer = nil
            if let fh = fileHandle {
                try? fh.synchronize()
                try? fh.close()
                fileHandle = nil
            }
            guard !resumed, let cont = continuation else {
                lock.unlock()
                timer?.cancel()
                return
            }
            resumed = true
            continuation = nil
            dataTask = nil
            lock.unlock()

            timer?.cancel()
            switch result {
            case .success(let outcome):
                cont.resume(returning: outcome)
            case .failure(let err):
                cont.resume(throwing: err)
            }
        }

        // Preserve `Range` and enforce HTTPS across GitHub Release -> Azure Blob 302 redirects.
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            guard let targetUrl = request.url, targetUrl.scheme?.lowercased() == "https" else {
                lock.lock()
                responseError = MarcoError.invalidFormat("更新包重定向到非 HTTPS 地址，已拒绝")
                lock.unlock()
                completionHandler(nil)
                return
            }
            var redirected = request
            redirected.httpShouldHandleCookies = false
            redirected.timeoutInterval = requestTimeout
            redirected.setValue("MarcoMovie-Updater", forHTTPHeaderField: "User-Agent")
            redirected.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
            if let range = requestRangeHeader {
                redirected.setValue(range, forHTTPHeaderField: "Range")
            }
            lock.lock()
            lastActivityUptime = ProcessInfo.processInfo.systemUptime
            lock.unlock()
            completionHandler(redirected)
        }

        func urlSession(
            _ session: URLSession,
            dataTask: URLSessionDataTask,
            didReceive response: URLResponse,
            completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
        ) {
            let now = ProcessInfo.processInfo.systemUptime
            lock.lock()
            didReceiveResponseHeaders = true
            lastActivityUptime = now
            lock.unlock()

            guard let http = response as? HTTPURLResponse else {
                lock.lock()
                responseError = MarcoError.networkFailure("更新包下载返回了无效响应")
                lock.unlock()
                completionHandler(.cancel)
                return
            }

            let code = http.statusCode
            if code == 416 {
                lock.lock()
                received416 = true
                lock.unlock()
                completionHandler(.cancel)
                return
            }

            guard (200...299).contains(code) else {
                lock.lock()
                httpStatusCode = code
                responseError = MarcoError.networkFailure("更新包下载失败 (HTTP \(code))")
                lock.unlock()
                completionHandler(.cancel)
                return
            }

            var progressSnapshot: (Int64, Int64)?
            do {
                let fm = FileManager.default
                if code == 206 {
                    guard existingBytes > 0,
                          fm.fileExists(atPath: partUrl.path),
                          let rangeInfo = AppUpdateService.parseContentRangeHeader(
                              http.value(forHTTPHeaderField: "Content-Range")
                          ),
                          rangeInfo.start == existingBytes
                    else {
                        lock.lock()
                        needsRestartFromZero = true
                        lock.unlock()
                        completionHandler(.cancel)
                        return
                    }
                    let fh = try FileHandle(forWritingTo: partUrl)
                    _ = try fh.seekToEnd()
                    let parsedTotal: Int64
                    if let total = rangeInfo.total, total > 0 {
                        parsedTotal = total
                    } else if http.expectedContentLength > 0 {
                        parsedTotal = existingBytes + http.expectedContentLength
                    } else {
                        parsedTotal = -1
                    }
                    lock.lock()
                    fileHandle = fh
                    receivedBytes = existingBytes
                    totalBytes = parsedTotal
                    lastProgressEmitUptime = now
                    progressSnapshot = (receivedBytes, totalBytes)
                    lock.unlock()
                } else {
                    if !fm.fileExists(atPath: partUrl.path) {
                        guard fm.createFile(atPath: partUrl.path, contents: nil) else {
                            throw MarcoError.storageError("无法创建更新包临时文件")
                        }
                    }
                    let fh = try FileHandle(forWritingTo: partUrl)
                    try fh.truncate(atOffset: 0)
                    let parsedTotal: Int64
                    if http.expectedContentLength > 0 {
                        parsedTotal = http.expectedContentLength
                    } else if let cl = http.value(forHTTPHeaderField: "Content-Length"),
                              let parsed = Int64(cl.trimmingCharacters(in: .whitespaces)),
                              parsed > 0
                    {
                        parsedTotal = parsed
                    } else {
                        parsedTotal = -1
                    }
                    lock.lock()
                    fileHandle = fh
                    receivedBytes = 0
                    totalBytes = parsedTotal
                    lastProgressEmitUptime = now
                    progressSnapshot = (0, totalBytes)
                    lock.unlock()
                }
            } catch {
                lock.lock()
                responseError = error
                try? fileHandle?.close()
                fileHandle = nil
                lock.unlock()
                completionHandler(.cancel)
                return
            }

            if let snap = progressSnapshot {
                onProgress?(
                    UpdateDownloadProgress(
                        bytesWritten: snap.0,
                        totalBytesExpected: snap.1,
                        isVerifyingSha256: false
                    )
                )
            }
            completionHandler(.allow)
        }

        func urlSession(
            _ session: URLSession,
            dataTask: URLSessionDataTask,
            didReceive data: Data
        ) {
            guard !data.isEmpty else { return }
            let now = ProcessInfo.processInfo.systemUptime
            var shouldCancel = false
            var emitSnapshot: (Int64, Int64)?

            lock.lock()
            lastActivityUptime = now
            if let fh = fileHandle, responseError == nil {
                do {
                    try fh.write(contentsOf: data)
                    receivedBytes += Int64(data.count)
                    bytesAddedInSegment += Int64(data.count)
                    if totalBytes > 0 && receivedBytes > totalBytes + 2 * 1024 * 1024 {
                        responseError = MarcoError.invalidFormat("更新包下载大小超出预期，已终止")
                        try? fh.close()
                        fileHandle = nil
                        shouldCancel = true
                    } else if now - lastProgressEmitUptime >= 0.12
                        || (totalBytes > 0 && receivedBytes >= totalBytes)
                    {
                        lastProgressEmitUptime = now
                        emitSnapshot = (receivedBytes, totalBytes)
                    }
                } catch {
                    responseError = error
                    try? fh.close()
                    fileHandle = nil
                    shouldCancel = true
                }
            } else {
                shouldCancel = true
            }
            lock.unlock()

            if let snap = emitSnapshot {
                onProgress?(
                    UpdateDownloadProgress(
                        bytesWritten: snap.0,
                        totalBytesExpected: snap.1,
                        isVerifyingSha256: false
                    )
                )
            }
            if shouldCancel {
                dataTask.cancel()
            }
        }

        // URLSessionDownloadDelegate conformance retained for download-task compatibility.
        func urlSession(
            _ session: URLSession,
            downloadTask: URLSessionDownloadTask,
            didWriteData bytesWritten: Int64,
            totalBytesWritten: Int64,
            totalBytesExpectedToWrite: Int64
        ) {
            onProgress?(
                UpdateDownloadProgress(
                    bytesWritten: totalBytesWritten,
                    totalBytesExpected: totalBytesExpectedToWrite,
                    isVerifyingSha256: false
                )
            )
        }

        func urlSession(
            _ session: URLSession,
            downloadTask: URLSessionDownloadTask,
            didFinishDownloadingTo location: URL
        ) {
            do {
                let fm = FileManager.default
                if fm.fileExists(atPath: partUrl.path) {
                    try? fm.removeItem(at: partUrl)
                }
                try fm.moveItem(at: location, to: partUrl)
            } catch {
                lock.lock()
                responseError = error
                lock.unlock()
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            lock.lock()
            let wasCancelled = cancelledByCaller
            let wasWatchdogTimeout = timedOutByWatchdog
            let is416 = received416
            let restartZero = needsRestartFromZero
            let savedStatusCode = httpStatusCode
            let savedResponseError = responseError
            let finalReceived = receivedBytes
            let finalTotal = totalBytes
            let added = bytesAddedInSegment
            lock.unlock()

            if wasCancelled {
                finish(with: .failure(CancellationError()))
                return
            }
            if is416 {
                finish(with: .success(.rangeNotSatisfiable))
                return
            }
            if restartZero {
                finish(with: .success(.restartFromZero))
                return
            }
            if wasWatchdogTimeout {
                finish(
                    with: .success(
                        .retryableFailure(
                            bytesWritten: finalReceived,
                            totalBytes: finalTotal,
                            bytesAdded: added,
                            error: URLError(.timedOut)
                        )
                    )
                )
                return
            }
            if let savedError = savedResponseError {
                if let code = savedStatusCode, AppUpdateService.isRetryableHttpStatus(code) {
                    finish(
                        with: .success(
                            .retryableFailure(
                                bytesWritten: finalReceived,
                                totalBytes: finalTotal,
                                bytesAdded: added,
                                error: savedError
                            )
                        )
                    )
                } else {
                    finish(with: .success(.nonRetryableFailure(statusCode: savedStatusCode, error: savedError)))
                }
                return
            }
            if let error = error {
                let nsErr = error as NSError
                if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled {
                    finish(with: .failure(CancellationError()))
                } else if AppUpdateService.isRetryableNetworkError(error) {
                    finish(
                        with: .success(
                            .retryableFailure(
                                bytesWritten: finalReceived,
                                totalBytes: finalTotal,
                                bytesAdded: added,
                                error: error
                            )
                        )
                    )
                } else {
                    finish(with: .success(.nonRetryableFailure(statusCode: savedStatusCode, error: error)))
                }
                return
            }

            // Detect premature TCP EOF where HTTP completed without error but fewer bytes arrived than Content-Length.
            if finalTotal > 0 && finalReceived < finalTotal {
                finish(
                    with: .success(
                        .retryableFailure(
                            bytesWritten: finalReceived,
                            totalBytes: finalTotal,
                            bytesAdded: added,
                            error: URLError(.networkConnectionLost)
                        )
                    )
                )
                return
            }

            finish(with: .success(.completed(bytesWritten: finalReceived, totalBytes: finalTotal)))
        }
    }

    private static func downloadResumableSegment(
        url: URL,
        partUrl: URL,
        existingBytes: Int64,
        configuration: URLSessionConfiguration,
        requestTimeout: TimeInterval,
        stallTimeout: TimeInterval,
        onProgress: (@Sendable (UpdateDownloadProgress) -> Void)?
    ) async throws -> SegmentDownloadOutcome {
        try Task.checkCancellation()

        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: requestTimeout)
        req.httpMethod = "GET"
        req.httpShouldHandleCookies = false
        req.setValue("MarcoMovie-Updater", forHTTPHeaderField: "User-Agent")
        req.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if existingBytes > 0 {
            req.setValue("bytes=\(existingBytes)-", forHTTPHeaderField: "Range")
        }

        let bridge = IpaDownloadDelegateBridge(
            partUrl: partUrl,
            existingBytes: existingBytes,
            requestTimeout: requestTimeout,
            stallTimeout: stallTimeout,
            onProgress: onProgress
        )
        let downloadSession = URLSession(configuration: configuration, delegate: bridge, delegateQueue: nil)
        defer { downloadSession.invalidateAndCancel() }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<SegmentDownloadOutcome, Error>) in
                let dataTask = downloadSession.dataTask(with: req)
                bridge.start(task: dataTask, continuation: continuation)
            }
        } onCancel: {
            bridge.cancel()
        }
    }

    private static func deterministicPartUrl(
        in directory: URL,
        fileName: String,
        expectedSha: String
    ) -> URL {
        directory.appendingPathComponent(".\(fileName).\(expectedSha.prefix(12)).part")
    }

    private static func fileByteSize(at url: URL) -> Int64 {
        guard FileManager.default.fileExists(atPath: url.path),
              let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value
        else {
            return 0
        }
        return max(0, size)
    }

    private static func cleanupStalePartFiles(in directory: URL, keepingFileName: String) {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
            return
        }
        for entry in entries where entry.lastPathComponent.hasSuffix(".part")
            && entry.lastPathComponent.hasPrefix(".")
            && entry.lastPathComponent != keepingFileName
        {
            try? fm.removeItem(at: entry)
        }
    }

    private static func candidateDownloadUrls(for release: AppUpdateRelease, preferIos14: Bool?) -> [URL] {
        var urls: [URL] = []
        guard let primary = URL(string: release.downloadUrl), isTrustedAssetUrl(primary) else {
            return urls
        }
        urls.append(primary)

        let cleanVer = stripLeadingV(release.version)
        let isIos14 = preferIos14 ?? release.downloadUrl.hasSuffix("-ios14-unsigned.ipa")
        let host = primary.host?.lowercased() ?? ""

        if host == "marcotv.wlj9919.top", !cleanVer.isEmpty {
            for assetName in expectedIosAssetNames(version: cleanVer, preferIos14: isIos14) {
                if let ghUrl = URL(string: "https://github.com/Pilipala9919/MarcoMovie/releases/download/ios-v\(cleanVer)/\(assetName)"),
                   isTrustedAssetUrl(ghUrl),
                   !urls.contains(ghUrl)
                {
                    urls.append(ghUrl)
                }
            }
        } else if host == "github.com", !isIos14 {
            let last = primary.lastPathComponent
            let base = primary.deletingLastPathComponent()
            let altName: String?
            if last.hasSuffix("-ios-iphone-ipad-unsigned.ipa") {
                altName = last.replacingOccurrences(of: "-ios-iphone-ipad-unsigned.ipa", with: "-ios-unsigned.ipa")
            } else if last.hasSuffix("-ios-unsigned.ipa") {
                altName = last.replacingOccurrences(of: "-ios-unsigned.ipa", with: "-ios-iphone-ipad-unsigned.ipa")
            } else {
                altName = nil
            }
            if let alt = altName {
                let altUrl = base.appendingPathComponent(alt)
                if isTrustedAssetUrl(altUrl) && !urls.contains(altUrl) {
                    urls.append(altUrl)
                }
            }
        }
        return urls
    }

    private static func parseContentRangeHeader(_ header: String?) -> (start: Int64, total: Int64?)? {
        guard let raw = header?.trimmingCharacters(in: .whitespacesAndNewlines),
              raw.lowercased().hasPrefix("bytes ")
        else {
            return nil
        }
        let spec = String(raw.dropFirst(6)).trimmingCharacters(in: .whitespaces)
        let slashParts = spec.split(separator: "/", maxSplits: 1)
        guard slashParts.count == 2 else { return nil }
        let rangePart = String(slashParts[0])
        let totalPart = String(slashParts[1]).trimmingCharacters(in: .whitespaces)
        let dashParts = rangePart.split(separator: "-", maxSplits: 1)
        guard dashParts.count == 2,
              let start = Int64(dashParts[0].trimmingCharacters(in: .whitespaces))
        else {
            return nil
        }
        let total = totalPart == "*" ? nil : Int64(totalPart)
        return (start, total)
    }

    private static func isRetryableHttpStatus(_ code: Int) -> Bool {
        code == 408 || code == 429 || (500...599).contains(code)
    }

    private static func isRetryableNetworkError(_ error: Error) -> Bool {
        let nsErr = error as NSError
        guard nsErr.domain == NSURLErrorDomain else { return false }
        switch nsErr.code {
        case NSURLErrorTimedOut,
             NSURLErrorCannotFindHost,
             NSURLErrorCannotConnectToHost,
             NSURLErrorNetworkConnectionLost,
             NSURLErrorDNSLookupFailed,
             NSURLErrorNotConnectedToInternet,
             NSURLErrorResourceUnavailable,
             NSURLErrorSecureConnectionFailed,
             NSURLErrorInternationalRoamingOff,
             NSURLErrorCallIsActive,
             NSURLErrorDataNotAllowed:
            return true
        default:
            return false
        }
    }

    // MARK: - Parsing & Version Comparison

    /// Preserved single-argument signature calling the full iOS 14 / 15+ aware manifest parser.
    public static func parseReleaseJson(_ data: Data) throws -> AppUpdateRelease {
        try parseReleaseJson(data, preferIos14: prefersIos14CompatPackage(), publicKeyHex: nil)
    }

    public static func parseReleaseJson(
        _ data: Data,
        preferIos14: Bool,
        publicKeyHex: String? = nil
    ) throws -> AppUpdateRelease {
        guard let rawObj = try? JSONSerialization.jsonObject(with: data) else {
            throw MarcoError.invalidFormat("更新清单不是有效的 JSON 格式")
        }
        if rawObj is [[String: Any]] {
            return try parseGithubReleasesJson(data, preferIos14: preferIos14)
        }
        guard let root = rawObj as? [String: Any] else {
            throw MarcoError.invalidFormat("更新清单不是有效的 JSON 对象")
        }

        let manifest: [String: Any]
        let hasSig = (root["signature"] ?? root["sig"]) != nil
        if let pubHex = publicKeyHex?.trimmingCharacters(in: .whitespacesAndNewlines), !pubHex.isEmpty {
            guard hasSig, verifyManifestSignature(root, publicKeyHex: pubHex),
                  let extracted = extractSignedPayload(root)
            else {
                throw MarcoError.invalidFormat("更新清单 Ed25519 签名校验失败")
            }
            manifest = extracted
        } else if root["payload"] != nil {
            guard let extracted = extractSignedPayload(root) else {
                throw MarcoError.invalidFormat("更新清单 payload 结构无效")
            }
            manifest = extracted
        } else {
            manifest = root
        }

        if let declaredPlatform = (manifest["platform"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !declaredPlatform.isEmpty,
           declaredPlatform.lowercased() != "ios"
        {
            throw MarcoError.invalidFormat("更新包平台不匹配（期望 ios，实际 \(declaredPlatform)）")
        }
        if (manifest["prerelease"] as? Bool) == true {
            throw MarcoError.invalidFormat("跳过预发布版本清单")
        }

        let rawVersion = ((manifest["version"] ?? manifest["versionName"] ?? manifest["tag_name"]) as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !rawVersion.isEmpty else {
            throw MarcoError.invalidFormat("更新清单缺少版本号")
        }
        let cleanVer = stripLeadingV(rawVersion)
        let buildNumber = ((manifest["build"] ?? manifest["buildNumber"] ?? manifest["versionCode"]) as? NSNumber)?.intValue ?? 0
        let notes = ((manifest["notes"] ?? manifest["releaseNotes"] ?? manifest["changelog"] ?? manifest["body"]) as? String) ?? ""
        let mandatory = (manifest["mandatory"] as? Bool) ?? (manifest["force"] as? Bool) ?? false
        let publishedAt = ((manifest["publishedAt"] ?? manifest["date"] ?? manifest["published_at"]) as? String) ?? ""

        // Select package according to iOS 14 vs iOS 15+ routing
        var assetDict: [String: Any]?
        let expectedNames = expectedIosAssetNames(version: cleanVer, preferIos14: preferIos14)
        if preferIos14 {
            if let pkgs = manifest["packages"] as? [String: Any] {
                for name in expectedNames {
                    if let cand = pkgs[name] as? [String: Any] {
                        assetDict = cand
                        break
                    }
                }
            }
            if assetDict == nil, let ios14 = manifest["ios14"] as? [String: Any] {
                assetDict = ios14
            }
            if assetDict == nil, let pkg = manifest["package"] as? [String: Any],
               let pkgUrl = pkg["url"] as? String, pkgUrl.hasSuffix("-ios14-unsigned.ipa")
            {
                assetDict = pkg
            }
        } else {
            if let pkg = manifest["package"] as? [String: Any],
               let pkgUrl = pkg["url"] as? String, !pkgUrl.hasSuffix("-ios14-unsigned.ipa")
            {
                assetDict = pkg
            }
            if assetDict == nil, let pkgs = manifest["packages"] as? [String: Any] {
                for name in expectedNames {
                    if let cand = pkgs[name] as? [String: Any] {
                        assetDict = cand
                        break
                    }
                }
            }
            if assetDict == nil, let iosPkg = manifest["ios"] as? [String: Any] {
                assetDict = iosPkg
            }
        }

        let downloadUrl: String
        let sha256: String
        if let asset = assetDict {
            downloadUrl = ((asset["url"] ?? asset["browser_download_url"]) as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            sha256 = (((asset["sha256"] ?? asset["digest"] ?? asset["checksum"]) as? String) ?? "")
                .replacingOccurrences(of: "sha256:", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
        } else {
            downloadUrl = ((manifest["url"] ?? manifest["downloadUrl"] ?? manifest["ipaUrl"]) as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            sha256 = (((manifest["sha256"] ?? manifest["checksum"]) as? String) ?? "")
                .replacingOccurrences(of: "sha256:", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
        }

        return AppUpdateRelease(
            version: rawVersion,
            buildNumber: buildNumber,
            releaseNotes: notes,
            downloadUrl: downloadUrl,
            sha256: sha256,
            mandatory: mandatory,
            publishedAt: publishedAt
        )
    }

    public static func parseGithubReleasesJson(
        _ data: Data,
        preferIos14: Bool = prefersIos14CompatPackage()
    ) throws -> AppUpdateRelease {
        guard let decoded = try? JSONSerialization.jsonObject(with: data) else {
            throw MarcoError.invalidFormat("GitHub Releases 响应格式无效")
        }
        let items: [[String: Any]]
        if let arr = decoded as? [[String: Any]] {
            items = arr
        } else if let single = decoded as? [String: Any] {
            items = [single]
        } else {
            throw MarcoError.invalidFormat("GitHub Releases 响应结构无效")
        }

        var candidates: [AppUpdateRelease] = []
        for item in items {
            if (item["draft"] as? Bool) == true || (item["prerelease"] as? Bool) == true {
                continue
            }
            let rawTag = ((item["tag_name"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawTag.isEmpty else { continue }
            let cleanVer = stripLeadingV(rawTag.hasPrefix("ios-") ? String(rawTag.dropFirst(4)) : rawTag)
            let expectedNames = Set(expectedIosAssetNames(version: cleanVer, preferIos14: preferIos14))
            guard let assets = item["assets"] as? [[String: Any]] else { continue }

            for asset in assets {
                let name = ((asset["name"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard expectedNames.contains(name),
                      let urlStr = (asset["browser_download_url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      let url = URL(string: urlStr),
                      isTrustedAssetUrl(url)
                else { continue }
                let digest = ((asset["digest"] as? String) ?? "")
                    .replacingOccurrences(of: "sha256:", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
                candidates.append(
                    AppUpdateRelease(
                        version: cleanVer,
                        buildNumber: 0,
                        releaseNotes: (item["body"] as? String) ?? "",
                        downloadUrl: urlStr,
                        sha256: digest,
                        mandatory: false,
                        publishedAt: (item["published_at"] as? String) ?? ""
                    )
                )
                break
            }
        }

        guard !candidates.isEmpty else {
            throw MarcoError.invalidFormat("未找到适用于当前 iOS 版本的正式更新包")
        }
        candidates.sort { lhs, rhs in
            compareVersion(currentVersion: lhs.version, remoteVersion: rhs.version) == .aheadOfChannel
        }
        return candidates[0]
    }

    public static func compareVersion(
        currentVersion: String,
        currentBuild: Int = 0,
        remoteVersion: String,
        remoteBuild: Int = 0
    ) -> UpdateVersionRelation {
        let curParts = parseSemverParts(currentVersion)
        let remParts = parseSemverParts(remoteVersion)
        let count = max(curParts.count, remParts.count)
        for i in 0..<count {
            let c = i < curParts.count ? curParts[i] : 0
            let r = i < remParts.count ? remParts[i] : 0
            if r > c { return .updateAvailable }
            if r < c { return .aheadOfChannel }
        }
        if remoteBuild > 0 && currentBuild > 0 {
            if remoteBuild > currentBuild { return .updateAvailable }
            if remoteBuild < currentBuild { return .aheadOfChannel }
        }
        return .upToDate
    }

    public static func verifySha256(data: Data, expectedHex: String) -> Bool {
        let expected = expectedHex.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard expected.count == 64 else { return false }
        let actual = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return actual == expected
    }

    /// Streams `fileUrl` in 256 KiB chunks through `CryptoKit.SHA256` with O(1) memory usage.
    public static func verifySha256(fileUrl: URL, expectedHex: String) throws -> Bool {
        let expected = expectedHex.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard expected.count == 64 else { return false }
        let handle = try FileHandle(forReadingFrom: fileUrl)
        defer { try? handle.close() }
        var hasher = SHA256()
        let chunkSize = 256 * 1024
        while true {
            let chunk: Data? = try autoreleasepool {
                try handle.read(upToCount: chunkSize)
            }
            guard let data = chunk, !data.isEmpty else { break }
            hasher.update(data: data)
        }
        let actual = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        return actual == expected
    }

    // MARK: - Private Helpers

    private static func stripLeadingV(_ raw: String) -> String {
        var clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.hasPrefix("v") || clean.hasPrefix("V") { clean.removeFirst() }
        return clean.components(separatedBy: CharacterSet(charactersIn: "-+")).first ?? clean
    }

    private static func parseSemverParts(_ raw: String) -> [Int] {
        stripLeadingV(raw).split(separator: ".").map { Int($0) ?? 0 }
    }

    private static func jsonStringLiteral(_ str: String) -> String {
        if let data = try? JSONSerialization.data(withJSONObject: [str]),
           let arr = String(data: data, encoding: .utf8),
           arr.count >= 2
        {
            return String(arr.dropFirst().dropLast())
        }
        return "\"\(str)\""
    }

    private static func decodeHex(_ hex: String) -> Data? {
        let bytes = Array(hex.utf8)
        guard bytes.count % 2 == 0 else { return nil }
        var out = Data(capacity: bytes.count / 2)
        var i = 0
        while i < bytes.count {
            guard let hi = hexVal(bytes[i]), let lo = hexVal(bytes[i + 1]) else { return nil }
            out.append((hi << 4) | lo)
            i += 2
        }
        return out
    }

    private static func hexVal(_ b: UInt8) -> UInt8? {
        if b >= 0x30 && b <= 0x39 { return b - 0x30 }
        if b >= 0x41 && b <= 0x46 { return b - 0x41 + 10 }
        if b >= 0x61 && b <= 0x66 { return b - 0x61 + 10 }
        return nil
    }

    private static let markdownLinkRegex = try? NSRegularExpression(pattern: #"\[([^\]\n]+)\]\([^\s)]+\)"#)
    private static let technicalParenRegex = try? NSRegularExpression(
        pattern: #"[（(][^）)]*(?:`[^`]+`|[A-Za-z_][A-Za-z0-9_./:-]{5,})[^）)]*[）)]"#
    )
    private static let multiSpaceRegex = try? NSRegularExpression(pattern: #"\s+"#)

    private static func countLeadingSpaces(_ rawLine: String) -> Int {
        var count = 0
        for ch in rawLine {
            if ch == " " {
                count += 1
            } else if ch == "\t" {
                count += 4
            } else {
                break
            }
        }
        return count
    }

    private static func extractMarkdownHeading(_ trimmedLine: String) -> String? {
        var idx = trimmedLine.startIndex
        var hashes = 0
        while idx < trimmedLine.endIndex && trimmedLine[idx] == "#" {
            hashes += 1
            idx = trimmedLine.index(after: idx)
        }
        guard (1...6).contains(hashes), idx < trimmedLine.endIndex, trimmedLine[idx] == " " else {
            return nil
        }
        let rest = trimmedLine[trimmedLine.index(after: idx)...].trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? nil : rest
    }

    private static func extractBulletContent(_ trimmedLine: String) -> String? {
        for prefix in ["- ", "* ", "• ", "· "] {
            if trimmedLine.hasPrefix(prefix) {
                let content = String(trimmedLine.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                return content.isEmpty ? nil : content
            }
        }
        var idx = trimmedLine.startIndex
        var digitCount = 0
        while idx < trimmedLine.endIndex && trimmedLine[idx].isASCII && trimmedLine[idx].isNumber {
            digitCount += 1
            idx = trimmedLine.index(after: idx)
        }
        guard digitCount > 0, idx < trimmedLine.endIndex else { return nil }
        let sep = trimmedLine[idx]
        guard sep == "." || sep == ")" || sep == "、" else { return nil }
        let afterSep = trimmedLine.index(after: idx)
        if sep == "、" {
            let content = trimmedLine[afterSep...].trimmingCharacters(in: .whitespaces)
            return content.isEmpty ? nil : content
        }
        guard afterSep < trimmedLine.endIndex, trimmedLine[afterSep] == " " else { return nil }
        let content = trimmedLine[trimmedLine.index(after: afterSep)...].trimmingCharacters(in: .whitespaces)
        return content.isEmpty ? nil : content
    }

    private static func stripMarkdownFormatting(_ raw: String) -> String {
        var text = raw
        if let linkRe = markdownLinkRegex {
            let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
            text = linkRe.stringByReplacingMatches(in: text, range: nsRange, withTemplate: "$1")
        }
        text = text.replacingOccurrences(of: "**", with: "")
        text = text.replacingOccurrences(of: "__", with: "")
        text = text.replacingOccurrences(of: "`", with: "")
        return text
    }

    private static func cleanSummaryLine(_ raw: String) -> String {
        var text = raw
        if let techRe = technicalParenRegex {
            let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
            text = techRe.stringByReplacingMatches(in: text, range: nsRange, withTemplate: "")
        }
        text = stripMarkdownFormatting(text)
        if let wsRe = multiSpaceRegex {
            let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
            text = wsRe.stringByReplacingMatches(in: text, range: nsRange, withTemplate: " ")
        }
        let trailingTrimChars = CharacterSet(charactersIn: " \t\r\n:：。；;，,")
        return text.trimmingCharacters(in: trailingTrimChars)
    }

    private static func containsSha256HexToken(_ lower: String) -> Bool {
        var run = 0
        for scalar in lower.unicodeScalars {
            let v = scalar.value
            let isHex = (v >= 0x30 && v <= 0x39) || (v >= 0x61 && v <= 0x66)
            if isHex {
                run += 1
                if run >= 32 { return true }
            } else {
                run = 0
            }
        }
        return false
    }

    private static func condenseSummaryLine(_ text: String, maxLength: Int) -> String {
        let trimmed = text.trimmingCharacters(in: CharacterSet(charactersIn: " \t\r\n:：。；;，,"))
        guard !trimmed.isEmpty, maxLength > 4 else { return trimmed }
        if trimmed.count <= maxLength {
            return trimmed
        }
        // Prefer cutting cleanly at the first Chinese/ASCII sentence or clause separator within bounds.
        let searchLimit = min(trimmed.count, maxLength + 4)
        let prefixStr = String(trimmed.prefix(searchLimit))
        for sep in ["。", "；", ";"] {
            if let range = prefixStr.range(of: sep) {
                let candidate = String(prefixStr[..<range.lowerBound]).trimmingCharacters(in: CharacterSet(charactersIn: " \t:：，,"))
                if candidate.count >= 10 && candidate.count <= maxLength {
                    return candidate
                }
            }
        }
        let hardPrefix = String(trimmed.prefix(maxLength))
        if let lastComma = hardPrefix.lastIndex(where: { $0 == "，" || $0 == "," || $0 == "、" }) {
            let candidate = String(hardPrefix[..<lastComma]).trimmingCharacters(in: CharacterSet(charactersIn: " \t:：，,"))
            if candidate.count >= max(10, maxLength / 2) {
                return candidate
            }
        }
        let cut = String(trimmed.prefix(maxLength - 1)).trimmingCharacters(in: CharacterSet(charactersIn: " \t:：，,。；;"))
        return cut + "…"
    }
}
