// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only
// Marco Movie iOS Core — Clean-Room AI OAuth Coordinator (PKCE RFC 7636 + Device Flow RFC 8628 + Single-Flight Refresh)

import CryptoKit
import Darwin
import Foundation
import Security

// MARK: - Single-Flight OAuth Token Refresh Actor

/// Deduplicates concurrent OAuth token refreshes per `instanceId` so a 401 burst or parallel
/// completion storm triggers strictly one outbound refresh request per provider instance.
public actor AiOAuthRefreshSingleFlight {
    private struct InFlightEntry {
        let token: UUID
        let task: Task<AiOAuthTokenBundle, Error>
    }

    private var entries: [String: InFlightEntry] = [:]

    public init() {}

    public func run(
        instanceId: String,
        operation: @escaping @Sendable () async throws -> AiOAuthTokenBundle
    ) async throws -> AiOAuthTokenBundle {
        let key = instanceId.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = entries[key] {
            return try await existing.task.value
        }

        let token = UUID()
        let task = Task<AiOAuthTokenBundle, Error> {
            try await operation()
        }
        entries[key] = InFlightEntry(token: token, task: task)
        defer {
            if entries[key]?.token == token {
                entries.removeValue(forKey: key)
            }
        }
        return try await task.value
    }

    public func inFlightCount(for instanceId: String) -> Int {
        let key = instanceId.trimmingCharacters(in: .whitespacesAndNewlines)
        return entries[key] != nil ? 1 : 0
    }

    public func reset() {
        for entry in entries.values {
            entry.task.cancel()
        }
        entries.removeAll()
    }
}

// MARK: - Supported OAuth / Subscription Providers

public enum AiOAuthProviderKind: String, CaseIterable, Codable, Hashable, Sendable {
    case openRouter = "openrouter"
    case githubCopilot = "github_copilot"
    case kimi = "kimi"
    case codex = "codex"
    case claude = "claude"
    case gemini = "gemini"

    public var displayNameZh: String {
        switch self {
        case .openRouter: return "OpenRouter"
        case .githubCopilot: return "GitHub Copilot"
        case .kimi: return "Kimi 订阅登录"
        case .codex: return "ChatGPT / Codex 订阅登录"
        case .claude: return "Claude 订阅登录"
        case .gemini: return "Gemini 订阅登录"
        }
    }

    public var authMode: AiAuthMode {
        switch self {
        case .openRouter: return .openRouterOAuth
        case .githubCopilot: return .githubCopilotDeviceFlow
        case .kimi: return .kimiOAuth
        case .codex: return .codexOAuth
        case .claude: return .claudeOAuth
        case .gemini: return .geminiOAuth
        }
    }

    /// Official PKCE/Device partners (OpenRouter, GitHub Copilot) do not require the third-party
    /// Terms-of-Service risk confirmation gate; experimental subscription OAuth modes strictly require it.
    public var requiresTermsRiskConfirmation: Bool {
        switch self {
        case .openRouter, .githubCopilot:
            return false
        case .kimi, .codex, .claude, .gemini:
            return true
        }
    }

    public var termsRiskWarningZh: String {
        switch self {
        case .openRouter:
            return "OpenRouter 官方支持通过 PKCE 授权签发独立 API Key，可随时在 OpenRouter 控制台吊销；凭证仅保存在本机系统 Keychain。"
        case .githubCopilot:
            return "GitHub Copilot 通过 GitHub 官方设备码（RFC 8628）授权登录您已有的 Copilot 订阅，令牌仅保存在本机系统 Keychain。"
        case .kimi:
            return "风险提示：Kimi 订阅 OAuth 登录属于实验性第三方订阅接入方式，可能受服务商服务条款调整、速率限制或账号风控影响。请仅在充分知晓并自行承担账号风险的前提下使用；所有令牌仅保存在本机系统 Keychain，不经过任何中转服务器。"
        case .codex:
            return "风险提示：ChatGPT / Codex 订阅 OAuth 登录属于实验性第三方订阅接入方式，可能违反部分订阅服务条款或触发风控限流。请充分知晓并自行承担账号风险，或改用官方 OpenAI API Key（BYOK）；所有令牌仅保存在本机系统 Keychain。"
        case .claude:
            return "风险提示：Claude 订阅 OAuth 登录属于实验性第三方订阅接入方式，可能违反部分订阅服务条款或触发风控限流。请充分知晓并自行承担账号风险，或改用官方 Anthropic API Key（BYOK）；所有令牌仅保存在本机系统 Keychain。"
        case .gemini:
            return "风险提示：Gemini 订阅 OAuth 登录属于实验性第三方订阅接入方式，可能受 Google OAuth 客户端配额、条款调整或账号风控影响。请充分知晓并自行承担账号风险，或改用 Google AI Studio 官方 API Key（BYOK）；所有令牌仅保存在本机系统 Keychain。"
        }
    }

    public var isDeviceFlow: Bool {
        switch self {
        case .githubCopilot, .kimi:
            return true
        case .openRouter, .codex, .claude, .gemini:
            return false
        }
    }

    public var isPkceFlow: Bool {
        !isDeviceFlow
    }

    public var defaultProtocol: AiApiProtocol {
        switch self {
        case .openRouter, .githubCopilot, .kimi, .codex:
            return .openaiCompatible
        case .claude:
            return .anthropicMessages
        case .gemini:
            return .geminiGenerateContent
        }
    }

    public var defaultBaseUrl: String {
        switch self {
        case .openRouter:
            return "https://openrouter.ai/api/v1"
        case .githubCopilot:
            return "https://api.githubcopilot.com"
        case .kimi:
            return "https://api.kimi.com/coding/v1"
        case .codex:
            return AiOAuthCoordinator.codexBackendBaseUrl
        case .claude:
            return "https://api.anthropic.com"
        case .gemini:
            return "https://generativelanguage.googleapis.com/v1beta"
        }
    }

    public var defaultModel: String {
        switch self {
        case .openRouter: return "openai/gpt-4o-mini"
        case .githubCopilot: return "gpt-4o"
        case .kimi: return "kimi-for-coding"
        case .codex: return "gpt-5.3-codex"
        case .claude: return "claude-3-5-haiku-latest"
        case .gemini: return "gemini-2.5-flash"
        }
    }

    public var defaultFastModel: String {
        switch self {
        case .openRouter: return "openai/gpt-4o-mini"
        case .githubCopilot: return "gpt-4o-mini"
        case .kimi: return "kimi-for-coding"
        case .codex: return "gpt-5.1-codex-mini"
        case .claude: return "claude-3-5-haiku-latest"
        case .gemini: return "gemini-2.5-flash"
        }
    }

    public var defaultCallbackUrl: String {
        switch self {
        case .codex:
            return AiOAuthCoordinator.codexRedirectUri
        case .openRouter, .githubCopilot, .kimi, .claude, .gemini:
            return "marcomovie://oauth/callback"
        }
    }

    public var defaultPresetId: String {
        switch self {
        case .openRouter: return "openrouter"
        case .githubCopilot: return "github_copilot"
        case .kimi: return "kimi_oauth"
        case .codex: return "codex_oauth"
        case .claude: return "claude_oauth"
        case .gemini: return "gemini_oauth"
        }
    }

    public var defaultClientId: String {
        switch self {
        case .openRouter:
            return ""
        case .githubCopilot:
            return "Iv1.b507a08c87ecfe98"
        case .kimi:
            return "17e5f671-d194-4dfb-9706-5516cb48c098"
        case .codex:
            return "app_EMoamEEZ73f0CkXaXp7hrann"
        case .claude:
            return "9d1c250a-e61b-44d9-88ed-5944d1962f5e"
        case .gemini:
            return "marco-movie-ios-gemini-oauth"
        }
    }

    public static func from(authMode: AiAuthMode, providerId: String = "") -> AiOAuthProviderKind? {
        switch authMode {
        case .openRouterOAuth:
            return .openRouter
        case .githubCopilotDeviceFlow:
            return .githubCopilot
        case .kimiOAuth:
            return .kimi
        case .codexOAuth:
            return .codex
        case .claudeOAuth:
            return .claude
        case .geminiOAuth:
            return .gemini
        case .oauth:
            let norm = providerId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            switch norm {
            case "openrouter", "openrouter_oauth":
                return .openRouter
            case "github_copilot", "github_copilot_device", "copilot":
                return .githubCopilot
            case "kimi", "kimi_oauth", "moonshot":
                return .kimi
            case "codex", "codex_oauth", "openai", "chatgpt":
                return .codex
            case "claude", "claude_oauth", "anthropic":
                return .claude
            case "gemini", "gemini_oauth", "google":
                return .gemini
            default:
                return nil
            }
        case .apiKey, .localNoAuth:
            return nil
        }
    }
}

// MARK: - PKCE & Device Code Session Models

public struct AiPkceAuthorizationRequest: Equatable, Sendable {
    public let provider: AiOAuthProviderKind
    public let authorizationUrl: URL
    public let callbackUrl: String
    public let codeVerifier: String
    public let codeChallenge: String
    public let state: String
    public let clientId: String
    public let createdAtEpochSec: Int64

    public init(
        provider: AiOAuthProviderKind,
        authorizationUrl: URL,
        callbackUrl: String,
        codeVerifier: String,
        codeChallenge: String,
        state: String,
        clientId: String = "",
        createdAtEpochSec: Int64 = Int64(Date().timeIntervalSince1970)
    ) {
        self.provider = provider
        self.authorizationUrl = authorizationUrl
        self.callbackUrl = callbackUrl
        self.codeVerifier = codeVerifier
        self.codeChallenge = codeChallenge
        self.state = state
        self.clientId = clientId
        self.createdAtEpochSec = createdAtEpochSec
    }

    public var callbackScheme: String {
        if let scheme = URL(string: callbackUrl)?.scheme?.lowercased(),
           scheme != "http" && scheme != "https" && !scheme.isEmpty
        {
            return scheme
        }
        return "marcomovie"
    }
}

public struct AiDeviceCodeSession: Equatable, Sendable {
    public let provider: AiOAuthProviderKind
    public let deviceCode: String
    public let userCode: String
    public let verificationUri: String
    public let verificationUriComplete: String
    public let expiresIn: Int
    public let intervalSeconds: Int
    public let clientId: String
    public let createdAtEpochSec: Int64

    public init(
        provider: AiOAuthProviderKind,
        deviceCode: String,
        userCode: String,
        verificationUri: String,
        verificationUriComplete: String = "",
        expiresIn: Int = 900,
        intervalSeconds: Int = 5,
        clientId: String = "",
        createdAtEpochSec: Int64 = Int64(Date().timeIntervalSince1970)
    ) {
        self.provider = provider
        self.deviceCode = deviceCode
        self.userCode = userCode
        self.verificationUri = verificationUri
        self.verificationUriComplete = verificationUriComplete
        self.expiresIn = max(1, expiresIn)
        self.intervalSeconds = max(1, intervalSeconds)
        self.clientId = clientId
        self.createdAtEpochSec = createdAtEpochSec
    }

    public var expiresAtEpochSec: Int64 {
        createdAtEpochSec + Int64(expiresIn)
    }
}

// MARK: - Clean-Room AI OAuth Coordinator

/// Coordinates RFC 7636 PKCE authorization, RFC 8628 Device Code polling, GitHub Copilot
/// short-lived session token minting, and single-flight OAuth2 refresh token rotation.
/// Strictly UIKit-free (macOS 13+ / iOS 14.0+) and guarded by Privacy Space + Ed25519 passcode gate.
public final class AiOAuthCoordinator: @unchecked Sendable {
    private struct CachedCopilotSession: Sendable {
        let token: String
        let expiresAtEpochSec: Int64
        let apiBaseUrlOverride: String?
    }

    public let storage: IOSStorageManager
    private let session: URLSession
    public let refreshSingleFlight: AiOAuthRefreshSingleFlight
    private let passcodeGate: () -> Bool
    private let nowProvider: () -> Date
    private let sleepProvider: (TimeInterval) async throws -> Void

    private let cacheLock = NSLock()
    private var copilotSessionCache: [String: CachedCopilotSession] = [:]

    public init(
        storage: IOSStorageManager,
        session: URLSession? = nil,
        refreshSingleFlight: AiOAuthRefreshSingleFlight = AiOAuthRefreshSingleFlight(),
        passcodeGate: @escaping () -> Bool = { false },
        nowProvider: @escaping () -> Date = { Date() },
        sleepProvider: @escaping (TimeInterval) async throws -> Void = { seconds in
            let clamped = max(0.01, seconds)
            try await Task.sleep(nanoseconds: UInt64(clamped * 1_000_000_000))
        }
    ) {
        self.storage = storage
        if let session = session {
            self.session = session
        } else {
            let cfg = URLSessionConfiguration.ephemeral
            cfg.timeoutIntervalForRequest = 30
            cfg.timeoutIntervalForResource = 60
            cfg.httpShouldSetCookies = false
            self.session = URLSession(configuration: cfg)
        }
        self.refreshSingleFlight = refreshSingleFlight
        self.passcodeGate = passcodeGate
        self.nowProvider = nowProvider
        self.sleepProvider = sleepProvider
    }

    public static let codexLoopbackPort: UInt16 = 1455
    public static let codexRedirectUri = "http://localhost:1455/auth/callback"
    public static let codexClientVersion = "0.180.0"
    public static var codexBackendBaseUrl: String {
        var comps = URLComponents()
        comps.scheme = "https"
        comps.host = "chatgpt.com"
        comps.path = "/backend-api/codex"
        return comps.string ?? ""
    }

    public struct CodexJwtClaims: Equatable, Sendable {
        public let accountId: String
        public let planType: String
        public let email: String

        public init(accountId: String = "", planType: String = "", email: String = "") {
            self.accountId = accountId
            self.planType = planType
            self.email = email
        }
    }

    public static func copilotHeaders() -> [String: String] {
        [
            "Editor-Version": "MarcoMovie/0.8.20",
            "Editor-Plugin-Version": "MarcoMovie/0.8.20",
            "Copilot-Integration-Id": "vscode-chat",
        ]
    }

    /// Extracts `chatgpt_account_id`, `chatgpt_plan_type`, and `email` from OpenAI / Codex JWT
    /// payload claims (`id_token` or `access_token`) without logging raw token contents.
    public static func extractCodexJwtClaims(
        idToken: String? = nil,
        accessToken: String? = nil
    ) -> CodexJwtClaims {
        func decodePayload(_ jwt: String?) -> [String: Any]? {
            guard let trimmed = jwt?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
                return nil
            }
            let parts = trimmed.split(separator: ".", omittingEmptySubsequences: false)
            guard parts.count >= 2 else { return nil }
            var b64 = String(parts[1])
                .replacingOccurrences(of: "-", with: "+")
                .replacingOccurrences(of: "_", with: "/")
            let rem = b64.count % 4
            if rem != 0 {
                b64 += String(repeating: "=", count: 4 - rem)
            }
            guard let data = Data(base64Encoded: b64),
                  let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            else {
                return nil
            }
            return obj
        }

        var accountId = ""
        var planType = ""
        var email = ""
        let authNamespace = "https://api.openai.com/auth"

        for claims in [decodePayload(idToken), decodePayload(accessToken)] {
            guard let claims = claims else { continue }
            if email.isEmpty, let rawEmail = claims["email"] as? String {
                email = rawEmail.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let authClaims = claims[authNamespace] as? [String: Any] {
                if accountId.isEmpty, let aid = authClaims["chatgpt_account_id"] as? String {
                    accountId = aid.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                if planType.isEmpty, let pt = authClaims["chatgpt_plan_type"] as? String {
                    planType = pt.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            if accountId.isEmpty, let aid = (claims["chatgpt_account_id"] as? String) ?? (claims["account_id"] as? String) {
                accountId = aid.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if planType.isEmpty, let pt = claims["chatgpt_plan_type"] as? String {
                planType = pt.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return CodexJwtClaims(accountId: accountId, planType: planType, email: email)
    }

    // MARK: - Hard Security Gates

    private func enforceSecurityGates(
        provider: AiOAuthProviderKind? = nil,
        termsRiskConfirmed: Bool? = nil,
        isPrivateSpace: Bool
    ) throws {
        guard !isPrivateSpace else {
            throw MarcoError.unsupported("隐私空间已硬性禁用 AI 订阅登录与联网请求")
        }
        guard passcodeGate() else {
            throw MarcoError.unsupported("AI 观影实验室需先通过 Ed25519 内测口令（MMAILAB1）解锁")
        }
        if let provider = provider, provider.requiresTermsRiskConfirmation {
            guard termsRiskConfirmed == true else {
                throw MarcoError.unsupported("请先阅读并确认第三方订阅登录条款与账号风险提示")
            }
        }
    }

    // MARK: - RFC 7636 PKCE Generators

    public static func generateCodeVerifier() -> String {
        WebdavBindCrypto.encodeBase64UrlNoPad(randomBytes(count: 32))
    }

    public func generateCodeVerifier() -> String {
        Self.generateCodeVerifier()
    }

    public static func computeS256CodeChallenge(verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return WebdavBindCrypto.encodeBase64UrlNoPad(Data(digest))
    }

    public func computeS256CodeChallenge(verifier: String) -> String {
        Self.computeS256CodeChallenge(verifier: verifier)
    }

    public static func generateStateNonce() -> String {
        WebdavBindCrypto.encodeBase64UrlNoPad(randomBytes(count: 24))
    }

    public func generateStateNonce() -> String {
        Self.generateStateNonce()
    }

    private static func randomBytes(count: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: max(1, count))
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status != errSecSuccess {
            var rng = SystemRandomNumberGenerator()
            for idx in 0..<bytes.count {
                bytes[idx] = UInt8.random(in: 0...255, using: &rng)
            }
        }
        return Data(bytes)
    }

    // MARK: - PKCE Authorization Flow (OpenRouter / Codex / Claude / Gemini)

    public func buildPkceRequest(
        provider: AiOAuthProviderKind,
        callbackUrl: String? = nil,
        clientId: String? = nil,
        termsRiskConfirmed: Bool = false,
        isPrivateSpace: Bool = false
    ) throws -> AiPkceAuthorizationRequest {
        try enforceSecurityGates(
            provider: provider,
            termsRiskConfirmed: termsRiskConfirmed,
            isPrivateSpace: isPrivateSpace
        )
        guard provider.isPkceFlow else {
            throw MarcoError.unsupported("\(provider.displayNameZh) 使用设备码登录流程，不支持 PKCE 跳转")
        }

        let trimmedClient = clientId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let effectiveClientId = trimmedClient.isEmpty ? provider.defaultClientId : trimmedClient

        let rawCallback = (callbackUrl ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanCallback: String
        if rawCallback.isEmpty {
            cleanCallback = provider.defaultCallbackUrl
        } else if provider == .codex
            && trimmedClient.isEmpty
            && rawCallback.lowercased().hasPrefix("marcomovie://")
        {
            cleanCallback = Self.codexRedirectUri
        } else {
            cleanCallback = rawCallback
        }
        guard !cleanCallback.isEmpty, URL(string: cleanCallback) != nil else {
            throw MarcoError.invalidFormat("OAuth 回调地址格式无效")
        }

        let verifier = Self.generateCodeVerifier()
        let challenge = Self.computeS256CodeChallenge(verifier: verifier)
        let state = Self.generateStateNonce()

        var comps = Self.authorizationEndpointComponents(for: provider)
        switch provider {
        case .openRouter:
            comps.queryItems = [
                URLQueryItem(name: "callback_url", value: cleanCallback),
                URLQueryItem(name: "code_challenge", value: challenge),
                URLQueryItem(name: "code_challenge_method", value: "S256"),
            ]
        case .codex:
            comps.queryItems = [
                URLQueryItem(name: "response_type", value: "code"),
                URLQueryItem(name: "client_id", value: effectiveClientId),
                URLQueryItem(name: "redirect_uri", value: cleanCallback),
                URLQueryItem(name: "scope", value: "openid profile email offline_access"),
                URLQueryItem(name: "code_challenge", value: challenge),
                URLQueryItem(name: "code_challenge_method", value: "S256"),
                URLQueryItem(name: "state", value: state),
                URLQueryItem(name: "codex_cli_simplified_flow", value: "true"),
                URLQueryItem(name: "originator", value: "codex_cli_rs"),
                URLQueryItem(name: "id_token_add_organizations", value: "true"),
            ]
        case .claude:
            comps.queryItems = [
                URLQueryItem(name: "code", value: "true"),
                URLQueryItem(name: "client_id", value: effectiveClientId),
                URLQueryItem(name: "response_type", value: "code"),
                URLQueryItem(name: "redirect_uri", value: cleanCallback),
                URLQueryItem(name: "scope", value: "org:create_api_key user:profile user:inference"),
                URLQueryItem(name: "code_challenge", value: challenge),
                URLQueryItem(name: "code_challenge_method", value: "S256"),
                URLQueryItem(name: "state", value: state),
            ]
        case .gemini:
            var genLangScopeComps = URLComponents()
            genLangScopeComps.scheme = "https"
            genLangScopeComps.host = "www.googleapis.com"
            genLangScopeComps.path = "/auth/generative-language"
            let genLangScope = genLangScopeComps.string ?? ""
            let scopes = [genLangScope, "openid", "email", "profile"]
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            comps.queryItems = [
                URLQueryItem(name: "client_id", value: effectiveClientId),
                URLQueryItem(name: "redirect_uri", value: cleanCallback),
                URLQueryItem(name: "response_type", value: "code"),
                URLQueryItem(name: "scope", value: scopes),
                URLQueryItem(name: "access_type", value: "offline"),
                URLQueryItem(name: "prompt", value: "consent"),
                URLQueryItem(name: "code_challenge", value: challenge),
                URLQueryItem(name: "code_challenge_method", value: "S256"),
                URLQueryItem(name: "state", value: state),
            ]
        case .githubCopilot, .kimi:
            throw MarcoError.unsupported("\(provider.displayNameZh) 不支持 PKCE 流程")
        }

        guard let authUrl = comps.url else {
            throw MarcoError.invalidFormat("无法构建 \(provider.displayNameZh) OAuth 授权地址")
        }

        return AiPkceAuthorizationRequest(
            provider: provider,
            authorizationUrl: authUrl,
            callbackUrl: cleanCallback,
            codeVerifier: verifier,
            codeChallenge: challenge,
            state: state,
            clientId: effectiveClientId,
            createdAtEpochSec: Int64(nowProvider().timeIntervalSince1970)
        )
    }

    /// Completes Codex authorization from either a pasted `http://localhost:1455/auth/callback?code=...`
    /// URL, a bare `code=...&state=...` query string, or a Codex CLI `auth.json` token payload.
    public func completeManualCodexInput(
        _ rawInput: String,
        pendingRequest: AiPkceAuthorizationRequest?,
        instanceId: String,
        termsRiskConfirmed: Bool = false,
        isPrivateSpace: Bool = false
    ) async throws -> AiOAuthTokenBundle {
        try enforceSecurityGates(
            provider: .codex,
            termsRiskConfirmed: termsRiskConfirmed,
            isPrivateSpace: isPrivateSpace
        )
        let cleanInstanceId = instanceId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanInstanceId.isEmpty else {
            throw MarcoError.invalidFormat("缺少目标 AI 服务实例标识")
        }
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw MarcoError.invalidFormat("请粘贴授权回调链接（含 code= 参数）或 Codex auth.json 令牌内容")
        }

        if trimmed.hasPrefix("{") {
            guard let data = trimmed.data(using: .utf8),
                  let decoded = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            else {
                throw MarcoError.invalidFormat("粘贴的 JSON 格式无效")
            }
            let tokensMap = (decoded["tokens"] as? [String: Any]) ?? decoded
            let accessToken = ((tokensMap["access_token"] as? String) ?? (tokensMap["accessToken"] as? String) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !accessToken.isEmpty else {
                throw MarcoError.invalidFormat("JSON 中缺少有效的 access_token 字段")
            }
            let refreshToken = ((tokensMap["refresh_token"] as? String) ?? (tokensMap["refreshToken"] as? String) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let idToken = ((tokensMap["id_token"] as? String) ?? (tokensMap["idToken"] as? String) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let claims = Self.extractCodexJwtClaims(idToken: idToken, accessToken: accessToken)
            let label: String
            if !claims.email.isEmpty && !claims.planType.isEmpty {
                label = "\(claims.email) (\(claims.planType))"
            } else if !claims.email.isEmpty {
                label = claims.email
            } else {
                label = claims.planType
            }
            let bundle = AiOAuthTokenBundle(
                providerId: AiOAuthProviderKind.codex.rawValue,
                accessToken: accessToken,
                refreshToken: refreshToken,
                expiresAtEpochSec: 0,
                tokenType: "Bearer",
                scope: "openid profile email offline_access",
                accountLabel: label,
                apiBaseUrlOverride: Self.codexBackendBaseUrl,
                updatedAtEpochSec: Int64(nowProvider().timeIntervalSince1970)
            )
            try storage.saveAiOAuthTokenBundle(bundle, forInstanceId: cleanInstanceId)
            return bundle
        }

        let normalizedUrlString: String
        if trimmed.lowercased().hasPrefix("http://")
            || trimmed.lowercased().hasPrefix("https://")
            || trimmed.lowercased().hasPrefix("marcomovie://")
        {
            normalizedUrlString = trimmed
        } else if trimmed.contains("code=") {
            let q = trimmed.hasPrefix("?") ? String(trimmed.dropFirst()) : trimmed
            normalizedUrlString = "\(Self.codexRedirectUri)?\(q)"
        } else {
            throw MarcoError.invalidFormat("未识别到授权码（code=），请粘贴完整的 localhost:1455 回调 URL 或 auth.json")
        }

        guard let pending = pendingRequest else {
            throw MarcoError.invalidFormat("当前没有待完成的授权会话，请先点击「打开浏览器一键授权」后再粘贴回调链接")
        }
        return try await completePkceAuthorization(
            request: pending,
            callbackUrl: normalizedUrlString,
            instanceId: cleanInstanceId,
            termsRiskConfirmed: termsRiskConfirmed,
            isPrivateSpace: isPrivateSpace
        )
    }

    public func completePkceAuthorization(
        request: AiPkceAuthorizationRequest,
        callbackUrl: String,
        instanceId: String,
        termsRiskConfirmed: Bool = false,
        isPrivateSpace: Bool = false
    ) async throws -> AiOAuthTokenBundle {
        guard let url = URL(string: callbackUrl.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw MarcoError.invalidFormat("OAuth 回调地址无效")
        }
        return try await completePkceAuthorization(
            request: request,
            callbackUrl: url,
            instanceId: instanceId,
            termsRiskConfirmed: termsRiskConfirmed,
            isPrivateSpace: isPrivateSpace
        )
    }

    public func completePkceAuthorization(
        request: AiPkceAuthorizationRequest,
        callbackUrl: URL,
        instanceId: String,
        termsRiskConfirmed: Bool = false,
        isPrivateSpace: Bool = false
    ) async throws -> AiOAuthTokenBundle {
        try enforceSecurityGates(
            provider: request.provider,
            termsRiskConfirmed: termsRiskConfirmed,
            isPrivateSpace: isPrivateSpace
        )

        let cleanInstanceId = instanceId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanInstanceId.isEmpty else {
            throw MarcoError.invalidFormat("缺少目标 AI 服务实例标识")
        }

        let params = Self.extractCallbackParameters(from: callbackUrl)
        if let oauthErr = params["error"], !oauthErr.isEmpty {
            let desc = params["error_description"] ?? ""
            let combined = desc.isEmpty ? oauthErr : "\(oauthErr): \(desc)"
            throw MarcoError.networkFailure("OAuth 授权被拒绝：\(AiService.redactSecret(combined))")
        }

        let returnedState = (params["state"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if request.provider != .openRouter {
            guard !request.state.isEmpty, returnedState == request.state else {
                throw MarcoError.invalidFormat("OAuth state 校验不匹配，已中止授权以防 CSRF 风险")
            }
        } else if !returnedState.isEmpty && !request.state.isEmpty && returnedState != request.state {
            throw MarcoError.invalidFormat("OAuth state 校验不匹配，已中止授权")
        }

        let code = (params["code"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else {
            throw MarcoError.invalidFormat("OAuth 回调缺少授权码（code）")
        }

        let nowSec = Int64(nowProvider().timeIntervalSince1970)
        if request.provider == .openRouter {
            guard let tokenUrl = Self.tokenEndpointUrl(for: .openRouter) else {
                throw MarcoError.invalidFormat("OpenRouter 令牌交换地址无效")
            }
            var urlReq = URLRequest(url: tokenUrl, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
            urlReq.httpMethod = "POST"
            urlReq.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            urlReq.setValue("application/json", forHTTPHeaderField: "Accept")
            let bodyObj: [String: Any] = [
                "code": code,
                "code_verifier": request.codeVerifier,
                "code_challenge_method": "S256",
            ]
            urlReq.httpBody = try JSONSerialization.data(withJSONObject: bodyObj)

            let (data, resp) = try await session.marcoData(for: urlReq)
            try validateOAuthHttpResponse(resp, data: data, context: "OpenRouter PKCE 换取密钥")

            guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                throw MarcoError.invalidFormat("OpenRouter 返回的授权响应无法解析")
            }
            let apiKey = ((obj["key"] as? String) ?? (obj["access_token"] as? String) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !apiKey.isEmpty else {
                throw MarcoError.invalidFormat("OpenRouter 授权响应中缺少有效密钥")
            }
            let accountLabel = ((obj["user_id"] as? String) ?? (obj["email"] as? String) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let bundle = AiOAuthTokenBundle(
                providerId: request.provider.rawValue,
                accessToken: apiKey,
                refreshToken: "",
                expiresAtEpochSec: 0,
                tokenType: "Bearer",
                scope: "",
                accountLabel: accountLabel,
                apiBaseUrlOverride: "",
                updatedAtEpochSec: nowSec
            )
            try storage.saveAiOAuthTokenBundle(bundle, forInstanceId: cleanInstanceId)
            try storage.setAiSecret(apiKey, forProfileId: cleanInstanceId)
            return bundle
        }

        guard let tokenUrl = Self.tokenEndpointUrl(for: request.provider) else {
            throw MarcoError.invalidFormat("无法构建 \(request.provider.displayNameZh) 令牌交换地址")
        }

        var formPairs: [(String, String)] = [
            ("grant_type", "authorization_code"),
            ("code", code),
            ("redirect_uri", request.callbackUrl),
            ("code_verifier", request.codeVerifier),
        ]
        if !request.clientId.isEmpty {
            formPairs.append(("client_id", request.clientId))
        }
        if request.provider == .claude && !request.state.isEmpty {
            formPairs.append(("state", request.state))
        }

        var urlReq = URLRequest(url: tokenUrl, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        urlReq.httpMethod = "POST"
        urlReq.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        urlReq.setValue("application/json", forHTTPHeaderField: "Accept")
        urlReq.httpBody = Self.encodeFormUrlEncoded(formPairs)

        let (data, resp) = try await session.marcoData(for: urlReq)
        try validateOAuthHttpResponse(resp, data: data, context: "\(request.provider.displayNameZh) OAuth 换取令牌")

        let defaultApiOverride = request.provider == .codex ? Self.codexBackendBaseUrl : ""
        let bundle = try parseOAuthTokenBundle(
            from: data,
            provider: request.provider,
            fallbackRefreshToken: "",
            fallbackScope: "",
            fallbackAccountLabel: "",
            fallbackApiBaseUrlOverride: defaultApiOverride,
            nowSec: nowSec
        )
        try storage.saveAiOAuthTokenBundle(bundle, forInstanceId: cleanInstanceId)
        return bundle
    }

    // MARK: - RFC 8628 Device Code Flow (GitHub Copilot / Kimi)

    public func requestDeviceCode(
        provider: AiOAuthProviderKind,
        clientId: String? = nil,
        termsRiskConfirmed: Bool = false,
        isPrivateSpace: Bool = false
    ) async throws -> AiDeviceCodeSession {
        try enforceSecurityGates(
            provider: provider,
            termsRiskConfirmed: termsRiskConfirmed,
            isPrivateSpace: isPrivateSpace
        )
        guard provider.isDeviceFlow else {
            throw MarcoError.unsupported("\(provider.displayNameZh) 不支持设备码登录流程")
        }

        let trimmedClient = clientId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let effectiveClientId = trimmedClient.isEmpty ? provider.defaultClientId : trimmedClient
        guard !effectiveClientId.isEmpty else {
            throw MarcoError.invalidFormat("缺少 OAuth client_id")
        }

        guard let deviceUrl = Self.deviceCodeEndpointUrl(for: provider) else {
            throw MarcoError.invalidFormat("无法构建 \(provider.displayNameZh) 设备码请求地址")
        }

        var formPairs: [(String, String)] = [("client_id", effectiveClientId)]
        if provider == .githubCopilot {
            formPairs.append(("scope", "read:user"))
        }

        var req = URLRequest(url: deviceUrl, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.httpBody = Self.encodeFormUrlEncoded(formPairs)

        let (data, resp) = try await session.marcoData(for: req)
        try validateOAuthHttpResponse(resp, data: data, context: "\(provider.displayNameZh) 获取设备码")

        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw MarcoError.invalidFormat("设备码响应格式无法解析")
        }
        let deviceCode = ((obj["device_code"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let userCode = ((obj["user_code"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !deviceCode.isEmpty, !userCode.isEmpty else {
            throw MarcoError.invalidFormat("设备码响应缺少 device_code 或 user_code")
        }

        let defaultVerifyUri: String = {
            switch provider {
            case .githubCopilot: return "https://github.com/login/device"
            case .kimi: return "https://auth.kimi.com"
            default: return ""
            }
        }()
        let verificationUri = ((obj["verification_uri"] as? String) ?? defaultVerifyUri)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let verificationUriComplete = ((obj["verification_uri_complete"] as? String) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let expiresIn = (obj["expires_in"] as? NSNumber)?.intValue ?? 900
        let interval = (obj["interval"] as? NSNumber)?.intValue ?? 5

        return AiDeviceCodeSession(
            provider: provider,
            deviceCode: deviceCode,
            userCode: userCode,
            verificationUri: verificationUri.isEmpty ? defaultVerifyUri : verificationUri,
            verificationUriComplete: verificationUriComplete,
            expiresIn: expiresIn,
            intervalSeconds: interval,
            clientId: effectiveClientId,
            createdAtEpochSec: Int64(nowProvider().timeIntervalSince1970)
        )
    }

    public func pollDeviceCodeToken(
        session deviceSession: AiDeviceCodeSession,
        instanceId: String,
        termsRiskConfirmed: Bool = false,
        isPrivateSpace: Bool = false
    ) async throws -> AiOAuthTokenBundle {
        try enforceSecurityGates(
            provider: deviceSession.provider,
            termsRiskConfirmed: termsRiskConfirmed,
            isPrivateSpace: isPrivateSpace
        )
        guard deviceSession.provider.isDeviceFlow else {
            throw MarcoError.unsupported("\(deviceSession.provider.displayNameZh) 不支持设备码轮询")
        }

        let cleanInstanceId = instanceId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanInstanceId.isEmpty else {
            throw MarcoError.invalidFormat("缺少目标 AI 服务实例标识")
        }

        guard let tokenUrl = Self.tokenEndpointUrl(for: deviceSession.provider) else {
            throw MarcoError.invalidFormat("无法构建 \(deviceSession.provider.displayNameZh) 设备码轮询地址")
        }

        var pollInterval = TimeInterval(max(1, deviceSession.intervalSeconds))
        let deadlineEpochSec = deviceSession.expiresAtEpochSec
        let maxPollAttempts = 300

        for _ in 0..<maxPollAttempts {
            if Task.isCancelled {
                throw CancellationError()
            }
            let nowSec = Int64(nowProvider().timeIntervalSince1970)
            if nowSec >= deadlineEpochSec {
                throw MarcoError.networkFailure("设备码已过期，请重新获取授权码")
            }

            let formPairs: [(String, String)] = [
                ("client_id", deviceSession.clientId),
                ("device_code", deviceSession.deviceCode),
                ("grant_type", "urn:ietf:params:oauth:grant-type:device_code"),
            ]
            var req = URLRequest(url: tokenUrl, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.httpBody = Self.encodeFormUrlEncoded(formPairs)

            let (data, resp) = try await session.marcoData(for: req)
            let statusCode = (resp as? HTTPURLResponse)?.statusCode ?? 200
            let jsonObj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]

            if let obj = jsonObj,
               let accessToken = (obj["access_token"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !accessToken.isEmpty
            {
                let doneNowSec = Int64(nowProvider().timeIntervalSince1970)
                var bundle = try parseOAuthTokenBundle(
                    from: data,
                    provider: deviceSession.provider,
                    fallbackRefreshToken: "",
                    fallbackScope: "",
                    fallbackAccountLabel: "",
                    fallbackApiBaseUrlOverride: "",
                    nowSec: doneNowSec
                )

                if deviceSession.provider == .githubCopilot {
                    let copilotSession = try await requestCopilotSessionToken(
                        githubToken: bundle.accessToken,
                        instanceId: cleanInstanceId
                    )
                    if let apiOverride = copilotSession.apiBaseUrlOverride, !apiOverride.isEmpty {
                        bundle.apiBaseUrlOverride = apiOverride
                    }
                }

                try storage.saveAiOAuthTokenBundle(bundle, forInstanceId: cleanInstanceId)
                return bundle
            }

            if let obj = jsonObj,
               let errCode = (obj["error"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
               !errCode.isEmpty
            {
                switch errCode {
                case "authorization_pending":
                    if Task.isCancelled { throw CancellationError() }
                    try await sleepProvider(pollInterval)
                    continue
                case "slow_down":
                    if let serverInterval = (obj["interval"] as? NSNumber)?.doubleValue, serverInterval > pollInterval {
                        pollInterval = serverInterval
                    } else {
                        pollInterval += 5
                    }
                    if Task.isCancelled { throw CancellationError() }
                    try await sleepProvider(pollInterval)
                    continue
                case "expired_token":
                    throw MarcoError.networkFailure("设备码已过期，请重新获取授权码")
                case "access_denied":
                    throw MarcoError.networkFailure("用户已拒绝或取消设备码授权")
                default:
                    let desc = (obj["error_description"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    let safeDetail = AiService.redactSecret(desc.isEmpty ? errCode : "\(errCode): \(desc)")
                    throw MarcoError.networkFailure("设备码授权失败：\(safeDetail)")
                }
            }

            guard (200...299).contains(statusCode) else {
                let detail = AiService.redactSecret(String(decoding: data.prefix(256), as: UTF8.self))
                throw MarcoError.networkFailure("设备码轮询异常（HTTP \(statusCode)）：\(detail)")
            }

            if Task.isCancelled { throw CancellationError() }
            try await sleepProvider(pollInterval)
        }

        throw MarcoError.networkFailure("设备码轮询已超时，请重新发起授权")
    }

    // MARK: - Single-Flight Token Resolution & Refresh

    public func validBearerToken(
        for instance: AiProviderInstance,
        forceRefresh: Bool = false,
        isPrivateSpace: Bool = false
    ) async throws -> (token: String, apiBaseUrlOverride: String?) {
        try await validBearerToken(
            for: instance,
            forceRefresh: forceRefresh,
            invalidatedToken: nil,
            isPrivateSpace: isPrivateSpace
        )
    }

    internal func validBearerToken(
        for instance: AiProviderInstance,
        forceRefresh: Bool,
        invalidatedToken: String?,
        isPrivateSpace: Bool
    ) async throws -> (token: String, apiBaseUrlOverride: String?) {
        try enforceSecurityGates(isPrivateSpace: isPrivateSpace)

        guard let provider = AiOAuthProviderKind.from(authMode: instance.authMode, providerId: instance.oauthProviderId) else {
            if let genericBundle = storage.aiOAuthTokenBundle(forInstanceId: instance.id),
               genericBundle.hasAccessToken
            {
                let overrideBase = genericBundle.apiBaseUrlOverride.trimmingCharacters(in: .whitespacesAndNewlines)
                return (genericBundle.accessToken, overrideBase.isEmpty ? nil : overrideBase)
            }
            throw MarcoError.invalidFormat("未识别的 OAuth 订阅服务商，请重新完成授权登录")
        }

        switch provider {
        case .openRouter:
            if let bundle = storage.aiOAuthTokenBundle(forInstanceId: instance.id), bundle.hasAccessToken {
                let overrideBase = bundle.apiBaseUrlOverride.trimmingCharacters(in: .whitespacesAndNewlines)
                return (bundle.accessToken, overrideBase.isEmpty ? nil : overrideBase)
            }
            let storedKey = storage.aiSecret(forProfileId: instance.id).trimmingCharacters(in: .whitespacesAndNewlines)
            if !storedKey.isEmpty {
                return (storedKey, nil)
            }
            throw MarcoError.invalidFormat("请先完成 OpenRouter PKCE 授权或配置 API Key")

        case .githubCopilot:
            let nowSec = Int64(nowProvider().timeIntervalSince1970)
            if let cached = cachedCopilotSession(forInstanceId: instance.id),
               nowSec < (cached.expiresAtEpochSec - 60)
            {
                if !forceRefresh || (invalidatedToken != nil && cached.token != invalidatedToken) {
                    return (cached.token, cached.apiBaseUrlOverride)
                }
            }

            let sessionBundle = try await refreshSingleFlight.run(instanceId: instance.id) { [self] in
                let checkNowSec = Int64(self.nowProvider().timeIntervalSince1970)
                if let cached = self.cachedCopilotSession(forInstanceId: instance.id),
                   checkNowSec < (cached.expiresAtEpochSec - 60),
                   (!forceRefresh || (invalidatedToken != nil && cached.token != invalidatedToken))
                {
                    return AiOAuthTokenBundle(
                        providerId: AiOAuthProviderKind.githubCopilot.rawValue,
                        accessToken: cached.token,
                        refreshToken: "",
                        expiresAtEpochSec: cached.expiresAtEpochSec,
                        tokenType: "Bearer",
                        scope: "",
                        accountLabel: "",
                        apiBaseUrlOverride: cached.apiBaseUrlOverride ?? "",
                        updatedAtEpochSec: checkNowSec
                    )
                }

                let persisted = self.storage.aiOAuthTokenBundle(forInstanceId: instance.id)
                let ghToken = (persisted?.accessToken ?? self.storage.aiSecret(forProfileId: instance.id))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !ghToken.isEmpty else {
                    throw MarcoError.invalidFormat("请先完成 GitHub Copilot 设备码授权登录")
                }

                let fresh = try await self.requestCopilotSessionToken(
                    githubToken: ghToken,
                    instanceId: instance.id
                )

                if let overrideUrl = fresh.apiBaseUrlOverride,
                   !overrideUrl.isEmpty,
                   var updatedPersisted = persisted,
                   updatedPersisted.apiBaseUrlOverride != overrideUrl
                {
                    updatedPersisted.apiBaseUrlOverride = overrideUrl
                    updatedPersisted.updatedAtEpochSec = Int64(self.nowProvider().timeIntervalSince1970)
                    try? self.storage.saveAiOAuthTokenBundle(updatedPersisted, forInstanceId: instance.id)
                }

                return AiOAuthTokenBundle(
                    providerId: AiOAuthProviderKind.githubCopilot.rawValue,
                    accessToken: fresh.token,
                    refreshToken: "",
                    expiresAtEpochSec: fresh.expiresAtEpochSec,
                    tokenType: "Bearer",
                    scope: "",
                    accountLabel: persisted?.accountLabel ?? "",
                    apiBaseUrlOverride: fresh.apiBaseUrlOverride ?? persisted?.apiBaseUrlOverride ?? "",
                    updatedAtEpochSec: Int64(self.nowProvider().timeIntervalSince1970)
                )
            }
            let overrideBase = sessionBundle.apiBaseUrlOverride.trimmingCharacters(in: .whitespacesAndNewlines)
            return (sessionBundle.accessToken, overrideBase.isEmpty ? nil : overrideBase)

        case .kimi, .codex, .claude, .gemini:
            guard let stored = storage.aiOAuthTokenBundle(forInstanceId: instance.id),
                  stored.hasAccessToken || stored.hasRefreshToken
            else {
                throw MarcoError.invalidFormat("请先完成 \(provider.displayNameZh) 授权登录")
            }

            let nowDate = nowProvider()
            if stored.hasAccessToken,
               !stored.isExpiredOrExpiringSoon(at: nowDate, leewaySeconds: 90),
               (!forceRefresh || (invalidatedToken != nil && stored.accessToken != invalidatedToken))
            {
                let overrideBase = stored.apiBaseUrlOverride.trimmingCharacters(in: .whitespacesAndNewlines)
                return (stored.accessToken, overrideBase.isEmpty ? nil : overrideBase)
            }

            let refreshed = try await refreshSingleFlight.run(instanceId: instance.id) { [self] in
                // Double-check storage inside single-flight in case another caller just rotated the token.
                let latest = self.storage.aiOAuthTokenBundle(forInstanceId: instance.id)
                let checkNow = self.nowProvider()
                if let latest = latest,
                   latest.hasAccessToken,
                   !latest.isExpiredOrExpiringSoon(at: checkNow, leewaySeconds: 90),
                   (!forceRefresh || (invalidatedToken != nil && latest.accessToken != invalidatedToken))
                {
                    return latest
                }

                guard let current = latest ?? self.storage.aiOAuthTokenBundle(forInstanceId: instance.id),
                      current.hasRefreshToken
                else {
                    throw MarcoError.networkFailure("\(provider.displayNameZh) 令牌已过期且无可用刷新令牌，请重新授权登录")
                }

                guard let tokenUrl = Self.tokenEndpointUrl(for: provider) else {
                    throw MarcoError.invalidFormat("无法构建 \(provider.displayNameZh) 令牌刷新地址")
                }

                let trimmedClient = instance.oauthClientId.trimmingCharacters(in: .whitespacesAndNewlines)
                let effectiveClientId = trimmedClient.isEmpty ? provider.defaultClientId : trimmedClient

                var formPairs: [(String, String)] = [
                    ("grant_type", "refresh_token"),
                    ("refresh_token", current.refreshToken),
                ]
                if !effectiveClientId.isEmpty {
                    formPairs.append(("client_id", effectiveClientId))
                }

                var req = URLRequest(url: tokenUrl, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
                req.httpMethod = "POST"
                req.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
                req.setValue("application/json", forHTTPHeaderField: "Accept")
                req.httpBody = Self.encodeFormUrlEncoded(formPairs)

                let (data, resp) = try await self.session.marcoData(for: req)
                try self.validateOAuthHttpResponse(resp, data: data, context: "\(provider.displayNameZh) 刷新 OAuth 令牌")

                let rotated = try self.parseOAuthTokenBundle(
                    from: data,
                    provider: provider,
                    fallbackRefreshToken: current.refreshToken,
                    fallbackScope: current.scope,
                    fallbackAccountLabel: current.accountLabel,
                    fallbackApiBaseUrlOverride: current.apiBaseUrlOverride,
                    nowSec: Int64(self.nowProvider().timeIntervalSince1970)
                )
                try self.storage.saveAiOAuthTokenBundle(rotated, forInstanceId: instance.id)
                return rotated
            }

            let overrideBase = refreshed.apiBaseUrlOverride.trimmingCharacters(in: .whitespacesAndNewlines)
            return (refreshed.accessToken, overrideBase.isEmpty ? nil : overrideBase)
        }
    }

    public func clearSessionCache(forInstanceId instanceId: String? = nil) {
        cacheLock.lock()
        if let rawId = instanceId?.trimmingCharacters(in: .whitespacesAndNewlines), !rawId.isEmpty {
            copilotSessionCache.removeValue(forKey: rawId)
        } else {
            copilotSessionCache.removeAll()
        }
        cacheLock.unlock()
    }

    // MARK: - Copilot Short-Lived Session Exchange & Cache Helpers

    private func cachedCopilotSession(forInstanceId instanceId: String) -> CachedCopilotSession? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return copilotSessionCache[instanceId]
    }

    private func requestCopilotSessionToken(
        githubToken: String,
        instanceId: String
    ) async throws -> CachedCopilotSession {
        var comps = URLComponents()
        comps.scheme = "https"
        comps.host = "api.github.com"
        comps.path = "/copilot_internal/v2/token"
        guard let url = comps.url else {
            throw MarcoError.invalidFormat("GitHub Copilot 会话换取地址无效")
        }

        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        req.httpMethod = "GET"
        req.setValue("token \(githubToken)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        for (header, value) in Self.copilotHeaders() {
            req.setValue(value, forHTTPHeaderField: header)
        }

        let (data, resp) = try await session.marcoData(for: req)
        try validateOAuthHttpResponse(resp, data: data, context: "GitHub Copilot 会话令牌换取")

        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let token = (obj["token"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !token.isEmpty
        else {
            throw MarcoError.invalidFormat("GitHub Copilot 会话响应缺少有效 token")
        }

        let nowSec = Int64(nowProvider().timeIntervalSince1970)
        let expiresAt = (obj["expires_at"] as? NSNumber)?.int64Value ?? (nowSec + 1500)
        let endpoints = obj["endpoints"] as? [String: Any]
        let apiEndpoint = (endpoints?["api"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedOverride = (apiEndpoint?.isEmpty == false) ? apiEndpoint : nil

        let cached = CachedCopilotSession(
            token: token,
            expiresAtEpochSec: expiresAt,
            apiBaseUrlOverride: normalizedOverride
        )
        cacheLock.lock()
        copilotSessionCache[instanceId] = cached
        cacheLock.unlock()
        return cached
    }

    // MARK: - Endpoint Builders (URLComponents — Public-Content Compliant)

    private static func authorizationEndpointComponents(for provider: AiOAuthProviderKind) -> URLComponents {
        var comps = URLComponents()
        comps.scheme = "https"
        switch provider {
        case .openRouter:
            comps.host = "openrouter.ai"
            comps.path = "/auth"
        case .codex:
            comps.host = "auth.openai.com"
            comps.path = "/oauth/authorize"
        case .claude:
            comps.host = "claude.ai"
            comps.path = "/oauth/authorize"
        case .gemini:
            comps.host = "accounts.google.com"
            comps.path = "/o/oauth2/v2/auth"
        case .githubCopilot:
            comps.host = "github.com"
            comps.path = "/login/device"
        case .kimi:
            comps.host = "auth.kimi.com"
            comps.path = "/api/oauth/device_authorization"
        }
        return comps
    }

    private static func deviceCodeEndpointUrl(for provider: AiOAuthProviderKind) -> URL? {
        var comps = URLComponents()
        comps.scheme = "https"
        switch provider {
        case .githubCopilot:
            comps.host = "github.com"
            comps.path = "/login/device/code"
        case .kimi:
            comps.host = "auth.kimi.com"
            comps.path = "/api/oauth/device_authorization"
        default:
            return nil
        }
        return comps.url
    }

    private static func tokenEndpointUrl(for provider: AiOAuthProviderKind) -> URL? {
        var comps = URLComponents()
        comps.scheme = "https"
        switch provider {
        case .openRouter:
            comps.host = "openrouter.ai"
            comps.path = "/api/v1/auth/keys"
        case .githubCopilot:
            comps.host = "github.com"
            comps.path = "/login/oauth/access_token"
        case .kimi:
            comps.host = "auth.kimi.com"
            comps.path = "/api/oauth/token"
        case .codex:
            comps.host = "auth.openai.com"
            comps.path = "/oauth/token"
        case .claude:
            comps.host = "console.anthropic.com"
            comps.path = "/v1/oauth/token"
        case .gemini:
            comps.host = "oauth2.googleapis.com"
            comps.path = "/token"
        }
        return comps.url
    }

    // MARK: - Wire Parsing & Encoding Helpers

    private func validateOAuthHttpResponse(_ resp: URLResponse, data: Data, context: String) throws {
        guard let http = resp as? HTTPURLResponse else { return }
        guard (200...299).contains(http.statusCode) else {
            let rawSnippet = String(decoding: data.prefix(256), as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let safeSnippet = AiService.redactSecret(rawSnippet)
            if http.statusCode == 401 || http.statusCode == 403 {
                throw MarcoError.networkFailure("\(context)鉴权失败（HTTP \(http.statusCode)）：\(safeSnippet)")
            }
            throw MarcoError.networkFailure("\(context)失败（HTTP \(http.statusCode)）：\(safeSnippet)")
        }
    }

    private func parseOAuthTokenBundle(
        from data: Data,
        provider: AiOAuthProviderKind,
        fallbackRefreshToken: String,
        fallbackScope: String,
        fallbackAccountLabel: String,
        fallbackApiBaseUrlOverride: String,
        nowSec: Int64
    ) throws -> AiOAuthTokenBundle {
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw MarcoError.invalidFormat("\(provider.displayNameZh) 令牌响应格式无法解析")
        }
        let accessToken = ((obj["access_token"] as? String) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !accessToken.isEmpty else {
            let errText = ((obj["error_description"] as? String) ?? (obj["error"] as? String) ?? "响应缺少 access_token")
            throw MarcoError.networkFailure("\(provider.displayNameZh) 令牌响应无效：\(AiService.redactSecret(errText))")
        }

        let newRefresh = ((obj["refresh_token"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveRefresh = newRefresh.isEmpty ? fallbackRefreshToken : newRefresh

        let expiresAt: Int64
        if let expAt = (obj["expires_at"] as? NSNumber)?.int64Value, expAt > 0 {
            expiresAt = expAt
        } else if let expiresIn = (obj["expires_in"] as? NSNumber)?.int64Value, expiresIn > 0 {
            expiresAt = nowSec + expiresIn
        } else {
            expiresAt = 0
        }

        let tokenType = ((obj["token_type"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap {
            $0.isEmpty ? nil : $0
        } ?? "Bearer"
        let scope = ((obj["scope"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap {
            $0.isEmpty ? nil : $0
        } ?? fallbackScope
        var accountLabel = (
            (obj["account_label"] as? String)
                ?? (obj["email"] as? String)
                ?? (obj["user"] as? String)
                ?? fallbackAccountLabel
        ).trimmingCharacters(in: .whitespacesAndNewlines)

        if provider == .codex {
            let idToken = obj["id_token"] as? String
            let claims = Self.extractCodexJwtClaims(idToken: idToken, accessToken: accessToken)
            if accountLabel.isEmpty {
                if !claims.email.isEmpty && !claims.planType.isEmpty {
                    accountLabel = "\(claims.email) (\(claims.planType))"
                } else if !claims.email.isEmpty {
                    accountLabel = claims.email
                } else if !claims.planType.isEmpty {
                    accountLabel = claims.planType
                }
            }
        }

        let apiOverride = ((obj["api_base_url"] as? String) ?? fallbackApiBaseUrlOverride)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return AiOAuthTokenBundle(
            providerId: provider.rawValue,
            accessToken: accessToken,
            refreshToken: effectiveRefresh,
            expiresAtEpochSec: expiresAt,
            tokenType: tokenType,
            scope: scope,
            accountLabel: accountLabel,
            apiBaseUrlOverride: apiOverride,
            updatedAtEpochSec: nowSec
        )
    }

    private static func extractCallbackParameters(from url: URL) -> [String: String] {
        var result: [String: String] = [:]
        if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            for item in comps.queryItems ?? [] {
                if let value = item.value {
                    result[item.name] = value
                }
            }
            if let fragment = comps.fragment, !fragment.isEmpty {
                var fragComps = URLComponents()
                fragComps.query = fragment
                for item in fragComps.queryItems ?? [] where result[item.name] == nil {
                    if let value = item.value {
                        result[item.name] = value
                    }
                }
            }
        }
        return result
    }

    private static func encodeFormUrlEncoded(_ pairs: [(String, String)]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let encoded = pairs.map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(k)=\(v)"
        }.joined(separator: "&")
        return Data(encoded.utf8)
    }
}

// MARK: - Loopback HTTP -> Custom Scheme Bridge for Codex OAuth (`localhost:1455`)

/// Lightweight loopback HTTP listener (`127.0.0.1` + `[::1]`) that accepts OpenAI Codex OAuth
/// callbacks on `http://localhost:1455/auth/callback?code=...&state=...`, immediately delivers
/// the callback URL to the app, and responds with `HTTP 302 Location: marcomovie://oauth/callback?...`
/// so `ASWebAuthenticationSession` closes cleanly on iOS without manual copy/paste.
public final class AiOAuthLoopbackCallbackServer: @unchecked Sendable {
    private let requestedPort: UInt16
    private let redirectToAppScheme: String
    private let onCallback: @Sendable (URL) -> Void
    private let queue = DispatchQueue(label: "com.pilipala.marcoMovie.ios.oauth-loopback", qos: .userInitiated)
    private let clientQueue = DispatchQueue(
        label: "com.pilipala.marcoMovie.ios.oauth-loopback.client",
        qos: .userInitiated,
        attributes: .concurrent
    )
    private let lock = NSLock()
    private let callbackOnce = MarcoOnceFlag()
    private var sources: [DispatchSourceRead] = []
    private var stopped = false
    private var _boundPort: UInt16 = 0

    public var boundPort: UInt16 {
        lock.lock()
        defer { lock.unlock() }
        return _boundPort
    }

    public init(
        port: UInt16 = AiOAuthCoordinator.codexLoopbackPort,
        redirectToAppScheme: String = "marcomovie://oauth/callback",
        onCallback: @escaping @Sendable (URL) -> Void
    ) {
        self.requestedPort = port
        self.redirectToAppScheme = redirectToAppScheme
        self.onCallback = onCallback
    }

    deinit {
        stop()
    }

    @discardableResult
    public func start() -> Bool {
        lock.lock()
        if stopped || !sources.isEmpty {
            let ok = !sources.isEmpty
            lock.unlock()
            return ok
        }
        lock.unlock()

        var created: [(DispatchSourceRead, UInt16)] = []
        if let v4 = makeIpv4Listener(port: requestedPort) {
            created.append(v4)
        }
        let v6Port = created.first?.1 ?? requestedPort
        if v6Port > 0, let v6 = makeIpv6Listener(port: v6Port) {
            created.append(v6)
        }

        guard !created.isEmpty else { return false }

        lock.lock()
        if stopped {
            lock.unlock()
            for (src, _) in created {
                src.cancel()
            }
            return false
        }
        _boundPort = created.first?.1 ?? requestedPort
        sources = created.map(\.0)
        lock.unlock()

        for (src, _) in created {
            src.resume()
        }
        return true
    }

    public func stop() {
        let toCancel: [DispatchSourceRead]
        lock.lock()
        stopped = true
        toCancel = sources
        sources.removeAll()
        lock.unlock()
        for src in toCancel {
            src.cancel()
        }
    }

    private func makeIpv4Listener(port: UInt16) -> (DispatchSourceRead, UInt16)? {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        var one: Int32 = 1
        _ = Darwin.setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        _ = Darwin.setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))
        _ = Darwin.setsockopt(fd, SOL_SOCKET, SO_REUSEPORT, &one, socklen_t(MemoryLayout<Int32>.size))
        let flags = Darwin.fcntl(fd, F_GETFL, 0)
        if flags >= 0 {
            _ = Darwin.fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr = in_addr(s_addr: UInt32(INADDR_LOOPBACK).bigEndian)

        let bindRc = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.bind(fd, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindRc == 0, Darwin.listen(fd, 16) == 0 else {
            _ = Darwin.close(fd)
            return nil
        }

        var boundAddr = sockaddr_in()
        var boundLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameRc = withUnsafeMutablePointer(to: &boundAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.getsockname(fd, sa, &boundLen)
            }
        }
        guard nameRc == 0 else {
            _ = Darwin.close(fd)
            return nil
        }
        let actualPort = UInt16(bigEndian: boundAddr.sin_port)
        let source = makeAcceptSource(listenFd: fd)
        return (source, actualPort)
    }

    private func makeIpv6Listener(port: UInt16) -> (DispatchSourceRead, UInt16)? {
        let fd = Darwin.socket(AF_INET6, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        var one: Int32 = 1
        _ = Darwin.setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        _ = Darwin.setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))
        _ = Darwin.setsockopt(fd, SOL_SOCKET, SO_REUSEPORT, &one, socklen_t(MemoryLayout<Int32>.size))
        _ = Darwin.setsockopt(fd, IPPROTO_IPV6, IPV6_V6ONLY, &one, socklen_t(MemoryLayout<Int32>.size))
        let flags = Darwin.fcntl(fd, F_GETFL, 0)
        if flags >= 0 {
            _ = Darwin.fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        }

        var addr = sockaddr_in6()
        addr.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
        addr.sin6_family = sa_family_t(AF_INET6)
        addr.sin6_port = port.bigEndian
        addr.sin6_addr = in6addr_loopback

        let bindRc = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.bind(fd, sa, socklen_t(MemoryLayout<sockaddr_in6>.size))
            }
        }
        guard bindRc == 0, Darwin.listen(fd, 16) == 0 else {
            _ = Darwin.close(fd)
            return nil
        }

        let source = makeAcceptSource(listenFd: fd)
        return (source, port)
    }

    private func makeAcceptSource(listenFd: Int32) -> DispatchSourceRead {
        let source = DispatchSource.makeReadSource(fileDescriptor: listenFd, queue: queue)
        source.setEventHandler { [weak self] in
            guard let self = self else { return }
            while true {
                let clientFd = Darwin.accept(listenFd, nil, nil)
                if clientFd < 0 {
                    break
                }
                self.clientQueue.async { [weak self] in
                    guard let self = self else {
                        _ = Darwin.close(clientFd)
                        return
                    }
                    self.handleClient(fd: clientFd)
                }
            }
        }
        source.setCancelHandler {
            _ = Darwin.close(listenFd)
        }
        return source
    }

    private func handleClient(fd: Int32) {
        var one: Int32 = 1
        _ = Darwin.setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        // Darwin `accept()` inherits `O_NONBLOCK` from the listening socket; switch the accepted
        // client descriptor back to blocking mode with bounded timeouts so `recv` waits for the
        // HTTP request bytes instead of failing immediately with EAGAIN.
        let cFlags = Darwin.fcntl(fd, F_GETFL, 0)
        if cFlags >= 0 && (cFlags & O_NONBLOCK) != 0 {
            _ = Darwin.fcntl(fd, F_SETFL, cFlags & ~O_NONBLOCK)
        }
        var tv = timeval(tv_sec: 2, tv_usec: 0)
        _ = Darwin.setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        _ = Darwin.setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        var requestBytes = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)
        let headerEndCrlf = Data([0x0D, 0x0A, 0x0D, 0x0A])
        let headerEndLf = Data([0x0A, 0x0A])
        while requestBytes.count < 16_384 {
            let n = Darwin.recv(fd, &chunk, chunk.count, 0)
            if n > 0 {
                requestBytes.append(contentsOf: chunk.prefix(n))
                if requestBytes.range(of: headerEndCrlf) != nil || requestBytes.range(of: headerEndLf) != nil {
                    break
                }
            } else if n < 0 && errno == EINTR {
                continue
            } else {
                break
            }
        }
        guard !requestBytes.isEmpty else {
            _ = Darwin.close(fd)
            return
        }
        let reqStr = String(decoding: requestBytes, as: UTF8.self)
        let firstLine = reqStr.split(separator: "\r\n", maxSplits: 1, omittingEmptySubsequences: false).first
            ?? reqStr.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first
            ?? ""
        let tokens = firstLine.split(separator: " ")
        let target = tokens.count >= 2 ? String(tokens[1]) : "/"

        if target.hasPrefix("/favicon.ico") {
            let noContent = "HTTP/1.1 204 No Content\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            sendAll(fd: fd, data: Data(noContent.utf8))
            _ = Darwin.shutdown(fd, SHUT_WR)
            _ = Darwin.close(fd)
            return
        }

        let effectivePort = boundPort > 0 ? boundPort : requestedPort
        let fullUrlStr = target.hasPrefix("/")
            ? "http://localhost:\(effectivePort)\(target)"
            : "http://localhost:\(effectivePort)/\(target)"
        let comps = URLComponents(string: fullUrlStr)
        let rawQuery = comps?.percentEncodedQuery ?? ""
        let redirectTarget = rawQuery.isEmpty ? redirectToAppScheme : "\(redirectToAppScheme)?\(rawQuery)"
        let safeHtmlHref = redirectTarget
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")

        let html = """
        <!doctype html>
        <html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
        <meta http-equiv="refresh" content="0;url=\(safeHtmlHref)">
        <title>Marco Movie 授权完成</title></head>
        <body style="font-family:-apple-system,sans-serif;text-align:center;padding:40px 20px;background:#111;color:#fff;">
        <h2>授权完成，正在返回 Marco Movie…</h2>
        <p><a href="\(safeHtmlHref)" style="color:#4da3ff;">如果未自动跳转，请点击此处返回应用</a></p>
        </body></html>
        """
        let bodyData = Data(html.utf8)
        let responseHead = "HTTP/1.1 302 Found\r\nLocation: \(redirectTarget)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(bodyData.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
        var payload = Data(responseHead.utf8)
        payload.append(bodyData)
        sendAll(fd: fd, data: payload)
        _ = Darwin.shutdown(fd, SHUT_WR)
        var drainTv = timeval(tv_sec: 0, tv_usec: 100_000)
        _ = Darwin.setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &drainTv, socklen_t(MemoryLayout<timeval>.size))
        var drainBuf = [UInt8](repeating: 0, count: 256)
        _ = Darwin.recv(fd, &drainBuf, drainBuf.count, 0)
        _ = Darwin.close(fd)

        if let cbUrl = comps?.url,
           (target.contains("code=") || target.contains("error=")),
           callbackOnce.tryClaim()
        {
            onCallback(cbUrl)
        }
    }

    private func sendAll(fd: Int32, data: Data) {
        data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            var sent = 0
            let total = data.count
            while sent < total {
                let rc = Darwin.send(fd, base.advanced(by: sent), total - sent, 0)
                if rc < 0 {
                    if errno == EINTR { continue }
                    break
                }
                if rc == 0 { break }
                sent += rc
            }
        }
    }
}

