// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only
// Marco Movie iOS — Subscription Account Quota Snapshot, Parsers & Live Fetcher (Codex / OpenRouter / Copilot / DeepSeek / Headers)

import Foundation

/// One rolling or billing quota window for an AI subscription account (e.g. 5-hour window, 7-day window, or credit cap).
public struct AiSubscriptionQuotaWindow: Codable, Equatable, Sendable {
    public let label: String
    public let usedPercent: Double
    public let remainingPercent: Double
    public let resetAtUnix: Int64?
    public let detailText: String

    public init(
        label: String,
        usedPercent: Double,
        remainingPercent: Double? = nil,
        resetAtUnix: Int64? = nil,
        detailText: String = ""
    ) {
        let clampedUsed = min(100.0, max(0.0, usedPercent))
        self.label = label
        self.usedPercent = clampedUsed
        if let rem = remainingPercent {
            self.remainingPercent = min(100.0, max(0.0, rem))
        } else {
            self.remainingPercent = max(0.0, 100.0 - clampedUsed)
        }
        self.resetAtUnix = resetAtUnix
        self.detailText = detailText
    }
}

/// Live or cached subscription quota summary for an AI provider instance.
public struct AiSubscriptionQuotaSnapshot: Codable, Equatable, Sendable {
    public let instanceId: String
    public let providerName: String
    public let planLabel: String
    public let accountLabel: String
    public let primaryWindow: AiSubscriptionQuotaWindow?
    public let secondaryWindow: AiSubscriptionQuotaWindow?
    public let creditsSummary: String?
    public let rateLimitSummary: String?
    public let sourceDescription: String
    public let statusNote: String
    public let fetchedAtUnix: Int64

    public init(
        instanceId: String,
        providerName: String,
        planLabel: String = "",
        accountLabel: String = "",
        primaryWindow: AiSubscriptionQuotaWindow? = nil,
        secondaryWindow: AiSubscriptionQuotaWindow? = nil,
        creditsSummary: String? = nil,
        rateLimitSummary: String? = nil,
        sourceDescription: String = "",
        statusNote: String = "",
        fetchedAtUnix: Int64 = Int64(Date().timeIntervalSince1970)
    ) {
        self.instanceId = instanceId
        self.providerName = providerName
        self.planLabel = planLabel
        self.accountLabel = accountLabel
        self.primaryWindow = primaryWindow
        self.secondaryWindow = secondaryWindow
        self.creditsSummary = creditsSummary
        self.rateLimitSummary = rateLimitSummary
        self.sourceDescription = sourceDescription
        self.statusNote = statusNote
        self.fetchedAtUnix = fetchedAtUnix
    }

    public var hasVisualQuotaMetrics: Bool {
        primaryWindow != nil || secondaryWindow != nil || !(creditsSummary ?? "").isEmpty || !(rateLimitSummary ?? "").isEmpty
    }
}

/// Pure-Foundation parsers and live fetch helpers for AI subscription account quotas.
public enum AiQuotaService {
    // MARK: - Endpoint Builders

    public static var codexUsageEndpointUrl: URL? {
        var comps = URLComponents()
        comps.scheme = "https"
        comps.host = "chatgpt.com"
        comps.path = "/backend-api/wham/usage"
        return comps.url
    }

    public static var openRouterKeyEndpointUrl: URL? {
        var comps = URLComponents()
        comps.scheme = "https"
        comps.host = "openrouter.ai"
        comps.path = "/api/v1/key"
        return comps.url
    }

    public static var githubCopilotUserEndpointUrl: URL? {
        var comps = URLComponents()
        comps.scheme = "https"
        comps.host = "api.github.com"
        comps.path = "/copilot_internal/user"
        return comps.url
    }

    public static var deepSeekBalanceEndpointUrl: URL? {
        var comps = URLComponents()
        comps.scheme = "https"
        comps.host = "api.deepseek.com"
        comps.path = "/user/balance"
        return comps.url
    }

    // MARK: - Formatting Helpers

    public static func formatPlanLabel(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        switch trimmed.lowercased() {
        case "plus": return "Plus"
        case "pro": return "Pro"
        case "team": return "Team"
        case "enterprise": return "Enterprise"
        case "free": return "Free"
        case "edu": return "Edu"
        case "copilot_pro", "individual", "pro_plus": return trimmed.replacingOccurrences(of: "_", with: " ").capitalized
        default: return trimmed.prefix(1).uppercased() + trimmed.dropFirst()
        }
    }

    public static func formatWindowLabel(seconds: Int64?, fallback: String) -> String {
        guard let sec = seconds, sec > 0 else { return fallback }
        if sec >= 86400 {
            let days = Int((Double(sec) / 86400.0).rounded())
            return "\(days) 天周期"
        }
        if sec >= 3600 {
            let hours = Int((Double(sec) / 3600.0).rounded())
            return "\(hours) 小时窗口"
        }
        let mins = max(1, Int((Double(sec) / 60.0).rounded()))
        return "\(mins) 分钟窗口"
    }

    public static func formatResetCountdown(resetAtUnix: Int64?, nowUnix: Int64) -> String {
        guard let reset = resetAtUnix, reset > 0 else { return "" }
        let delta = reset - nowUnix
        if delta <= 60 {
            return "即将重置"
        }
        let totalMinutes = Int(delta / 60)
        let days = totalMinutes / (24 * 60)
        let hours = (totalMinutes % (24 * 60)) / 60
        let mins = totalMinutes % 60
        if days > 0 {
            return hours > 0 ? "\(days)天\(hours)小时后重置" : "\(days)天后重置"
        }
        if hours > 0 {
            return mins > 0 ? "\(hours)小时\(mins)分后重置" : "\(hours)小时后重置"
        }
        return "\(mins)分钟后重置"
    }

    public static func parseIso8601Epoch(_ raw: String?) -> Int64? {
        guard let str = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !str.isEmpty else {
            return nil
        }
        let f1 = ISO8601DateFormatter()
        f1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f1.date(from: str) {
            return Int64(d.timeIntervalSince1970)
        }
        let f2 = ISO8601DateFormatter()
        f2.formatOptions = [.withInternetDateTime]
        if let d = f2.date(from: str) {
            return Int64(d.timeIntervalSince1970)
        }
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(secondsFromGMT: 0)
        df.dateFormat = "yyyy-MM-dd"
        if let d = df.date(from: str) {
            return Int64(d.timeIntervalSince1970)
        }
        return nil
    }

    // MARK: - Provider JSON Parsers

    /// Parses ChatGPT / Codex `/backend-api/wham/usage` JSON payload.
    public static func parseCodexUsagePayload(
        _ data: Data,
        instanceId: String,
        providerName: String,
        fallbackAccountLabel: String,
        fallbackPlanLabel: String,
        nowUnix: Int64 = Int64(Date().timeIntervalSince1970)
    ) -> AiSubscriptionQuotaSnapshot? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }
        let rawPlan = (root["plan_type"] as? String) ?? fallbackPlanLabel
        let plan = formatPlanLabel(rawPlan)
        let email = (root["email"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let account = !email.isEmpty ? email : fallbackAccountLabel

        func parseWindow(_ dict: [String: Any]?, fallbackLabel: String) -> AiSubscriptionQuotaWindow? {
            guard let dict else { return nil }
            let used: Double? = (dict["used_percent"] as? NSNumber)?.doubleValue
                ?? (dict["usedPercent"] as? NSNumber)?.doubleValue
            guard let usedPct = used else { return nil }
            let windowSec = (dict["limit_window_seconds"] as? NSNumber)?.int64Value
                ?? (dict["limitWindowSeconds"] as? NSNumber)?.int64Value
            var resetUnix = (dict["reset_at"] as? NSNumber)?.int64Value
                ?? (dict["resetAt"] as? NSNumber)?.int64Value
            if resetUnix == nil, let resetAfter = (dict["reset_after_seconds"] as? NSNumber)?.int64Value, resetAfter > 0 {
                resetUnix = nowUnix + resetAfter
            }
            let remaining = max(0.0, min(100.0, 100.0 - usedPct))
            let resetText = formatResetCountdown(resetAtUnix: resetUnix, nowUnix: nowUnix)
            let detail = resetText.isEmpty
                ? "剩余 \(Int(remaining.rounded()))%"
                : "剩余 \(Int(remaining.rounded()))% · \(resetText)"
            return AiSubscriptionQuotaWindow(
                label: formatWindowLabel(seconds: windowSec, fallback: fallbackLabel),
                usedPercent: usedPct,
                remainingPercent: remaining,
                resetAtUnix: resetUnix,
                detailText: detail
            )
        }

        let rateLimit = (root["rate_limit"] as? [String: Any])
            ?? (root["code_review_rate_limit"] as? [String: Any])
        let primary = parseWindow(rateLimit?["primary_window"] as? [String: Any], fallbackLabel: "5 小时窗口")
        let secondary = parseWindow(rateLimit?["secondary_window"] as? [String: Any], fallbackLabel: "7 天周期")

        var creditsText: String?
        if let credits = root["credits"] as? [String: Any] {
            let unlimited = (credits["unlimited"] as? Bool) ?? false
            let hasCredits = (credits["has_credits"] as? Bool) ?? false
            if unlimited {
                creditsText = "无限扩展额度"
            } else if hasCredits {
                if let balStr = credits["balance"] as? String, !balStr.isEmpty {
                    creditsText = "扩展余额：\(balStr)"
                } else if let balNum = credits["balance"] as? NSNumber {
                    creditsText = String(format: "扩展余额：$%.2f", balNum.doubleValue)
                }
            }
        }

        let limitReached = (rateLimit?["limit_reached"] as? Bool) ?? false
        let note = limitReached ? "当前周期额度已用尽，等待窗口重置" : "实时同步自 ChatGPT 订阅账户"

        return AiSubscriptionQuotaSnapshot(
            instanceId: instanceId,
            providerName: providerName,
            planLabel: plan.isEmpty ? "ChatGPT 订阅" : plan,
            accountLabel: account,
            primaryWindow: primary,
            secondaryWindow: secondary,
            creditsSummary: creditsText,
            rateLimitSummary: nil,
            sourceDescription: "ChatGPT 订阅实时额度",
            statusNote: note,
            fetchedAtUnix: nowUnix
        )
    }

    /// Parses OpenRouter `GET /api/v1/key` JSON payload.
    public static func parseOpenRouterKeyPayload(
        _ data: Data,
        instanceId: String,
        providerName: String,
        fallbackAccountLabel: String,
        nowUnix: Int64 = Int64(Date().timeIntervalSince1970)
    ) -> AiSubscriptionQuotaSnapshot? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }
        let body = (root["data"] as? [String: Any]) ?? root
        let label = ((body["label"] as? String) ?? fallbackAccountLabel).trimmingCharacters(in: .whitespacesAndNewlines)
        let isFree = (body["is_free_tier"] as? Bool) ?? false
        let usage = (body["usage"] as? NSNumber)?.doubleValue ?? 0.0
        let limit = (body["limit"] as? NSNumber)?.doubleValue
        let remaining = (body["limit_remaining"] as? NSNumber)?.doubleValue

        var primary: AiSubscriptionQuotaWindow?
        let creditsSummary: String
        if let limit, limit > 0 {
            let effRemaining = remaining ?? max(0.0, limit - usage)
            let usedPct = min(100.0, max(0.0, (usage / limit) * 100.0))
            let remPct = max(0.0, 100.0 - usedPct)
            creditsSummary = String(format: "剩余 $%.3f / $%.2f（已用 $%.3f）", effRemaining, limit, usage)
            primary = AiSubscriptionQuotaWindow(
                label: "OpenRouter 额度",
                usedPercent: usedPct,
                remainingPercent: remPct,
                resetAtUnix: nil,
                detailText: String(format: "剩余 $%.3f · %.0f%%", effRemaining, remPct)
            )
        } else if let remaining {
            creditsSummary = String(format: "可用余额 $%.3f（累计已用 $%.3f）", remaining, usage)
        } else {
            creditsSummary = String(format: "累计已用 $%.3f · 无单密钥硬上限", usage)
        }

        return AiSubscriptionQuotaSnapshot(
            instanceId: instanceId,
            providerName: providerName,
            planLabel: isFree ? "Free Tier" : "OpenRouter",
            accountLabel: label,
            primaryWindow: primary,
            secondaryWindow: nil,
            creditsSummary: creditsSummary,
            rateLimitSummary: nil,
            sourceDescription: "OpenRouter /api/v1/key",
            statusNote: "实时同步自 OpenRouter 账户",
            fetchedAtUnix: nowUnix
        )
    }

    /// Parses GitHub Copilot `GET /copilot_internal/user` JSON payload.
    public static func parseCopilotUserPayload(
        _ data: Data,
        instanceId: String,
        providerName: String,
        fallbackAccountLabel: String,
        nowUnix: Int64 = Int64(Date().timeIntervalSince1970)
    ) -> AiSubscriptionQuotaSnapshot? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }
        let rawPlan = (root["copilot_plan"] as? String)
            ?? (root["access_type_sku"] as? String)
            ?? "Copilot"
        let plan = formatPlanLabel(rawPlan)
        let resetRaw = (root["quota_reset_date_utc"] as? String) ?? (root["quota_reset_date"] as? String)
        let resetUnix = parseIso8601Epoch(resetRaw)
        let resetCountdown = formatResetCountdown(resetAtUnix: resetUnix, nowUnix: nowUnix)

        func parseCopilotBucket(_ dict: [String: Any]?, title: String) -> AiSubscriptionQuotaWindow? {
            guard let dict else { return nil }
            let unlimited = (dict["unlimited"] as? Bool) ?? false
            if unlimited {
                return AiSubscriptionQuotaWindow(
                    label: title,
                    usedPercent: 0,
                    remainingPercent: 100,
                    resetAtUnix: resetUnix,
                    detailText: "不限次数"
                )
            }
            let pctRemaining: Double? = (dict["percent_remaining"] as? NSNumber)?.doubleValue
            let entitlement = (dict["entitlement"] as? NSNumber)?.intValue
            let remainingCount = (dict["remaining"] as? NSNumber)?.intValue
            let computedRemPct: Double
            if let pctRemaining {
                computedRemPct = min(100.0, max(0.0, pctRemaining))
            } else if let entitlement, entitlement > 0, let remainingCount {
                computedRemPct = min(100.0, max(0.0, (Double(remainingCount) / Double(entitlement)) * 100.0))
            } else {
                return nil
            }
            var detail: String
            if let entitlement, let remainingCount {
                detail = "剩余 \(remainingCount)/\(entitlement)（\(Int(computedRemPct.rounded()))%）"
            } else {
                detail = "剩余 \(Int(computedRemPct.rounded()))%"
            }
            if !resetCountdown.isEmpty {
                detail += " · \(resetCountdown)"
            }
            return AiSubscriptionQuotaWindow(
                label: title,
                usedPercent: 100.0 - computedRemPct,
                remainingPercent: computedRemPct,
                resetAtUnix: resetUnix,
                detailText: detail
            )
        }

        let snapshots = root["quota_snapshots"] as? [String: Any]
        let primary = parseCopilotBucket(snapshots?["premium_interactions"] as? [String: Any], title: "高级请求额度")
        let secondary = parseCopilotBucket(snapshots?["chat"] as? [String: Any], title: "对话额度")

        var creditsText: String?
        if primary == nil && secondary == nil {
            creditsText = resetCountdown.isEmpty ? "订阅有效" : "订阅有效 · \(resetCountdown)"
        }

        return AiSubscriptionQuotaSnapshot(
            instanceId: instanceId,
            providerName: providerName,
            planLabel: plan,
            accountLabel: fallbackAccountLabel,
            primaryWindow: primary,
            secondaryWindow: secondary,
            creditsSummary: creditsText,
            rateLimitSummary: nil,
            sourceDescription: "GitHub Copilot 订阅接口",
            statusNote: "实时同步自 GitHub Copilot",
            fetchedAtUnix: nowUnix
        )
    }

    /// Parses DeepSeek `GET /user/balance` JSON payload.
    public static func parseDeepSeekBalancePayload(
        _ data: Data,
        instanceId: String,
        providerName: String,
        fallbackAccountLabel: String,
        nowUnix: Int64 = Int64(Date().timeIntervalSince1970)
    ) -> AiSubscriptionQuotaSnapshot? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }
        let available = (root["is_available"] as? Bool) ?? true
        let infos = (root["balance_infos"] as? [[String: Any]]) ?? []
        var parts: [String] = []
        for info in infos {
            let currency = ((info["currency"] as? String) ?? "CNY").uppercased()
            let symbol = (currency == "USD") ? "$" : (currency == "CNY" ? "¥" : "\(currency) ")
            let total = (info["total_balance"] as? String)
                ?? (info["total_balance"] as? NSNumber).map { String(format: "%.2f", $0.doubleValue) }
                ?? ""
            if !total.isEmpty {
                parts.append("\(symbol)\(total)")
            }
        }
        let summary = parts.isEmpty
            ? (available ? "账户可用" : "余额不足")
            : "可用余额：\(parts.joined(separator: " · "))"
        return AiSubscriptionQuotaSnapshot(
            instanceId: instanceId,
            providerName: providerName,
            planLabel: available ? "API 余额" : "已欠费",
            accountLabel: fallbackAccountLabel,
            primaryWindow: nil,
            secondaryWindow: nil,
            creditsSummary: summary,
            rateLimitSummary: nil,
            sourceDescription: "DeepSeek /user/balance",
            statusNote: available ? "实时同步自 DeepSeek 账户" : "账户余额不足，请及时充值",
            fetchedAtUnix: nowUnix
        )
    }

    /// Extracts rate-limit & subscription window metrics from live HTTP response headers (`x-codex-*`, `x-ratelimit-*`, `anthropic-ratelimit-*`).
    public static func parseQuotaFromResponseHeaders(
        _ headers: [AnyHashable: Any],
        instanceId: String,
        providerName: String,
        planLabel: String = "",
        accountLabel: String = "",
        nowUnix: Int64 = Int64(Date().timeIntervalSince1970)
    ) -> AiSubscriptionQuotaSnapshot? {
        var lowerMap: [String: String] = [:]
        for (k, v) in headers {
            lowerMap[String(describing: k).lowercased()] = String(describing: v).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // 1. Codex / ChatGPT live window headers (`x-codex-primary-used-percent`, `x-codex-secondary-used-percent`)
        let codexPrimaryUsed = lowerMap["x-codex-primary-used-percent"].flatMap(Double.init)
        let codexSecondaryUsed = lowerMap["x-codex-secondary-used-percent"].flatMap(Double.init)
        if codexPrimaryUsed != nil || codexSecondaryUsed != nil {
            let pReset = lowerMap["x-codex-primary-reset-at"].flatMap(Int64.init)
            let pWindowMin = lowerMap["x-codex-primary-window-minutes"].flatMap(Int64.init)
            let sReset = lowerMap["x-codex-secondary-reset-at"].flatMap(Int64.init)
            let sWindowMin = lowerMap["x-codex-secondary-window-minutes"].flatMap(Int64.init)

            let primary = codexPrimaryUsed.map { used -> AiSubscriptionQuotaWindow in
                let rem = max(0.0, min(100.0, 100.0 - used))
                let cd = formatResetCountdown(resetAtUnix: pReset, nowUnix: nowUnix)
                return AiSubscriptionQuotaWindow(
                    label: formatWindowLabel(seconds: pWindowMin.map { $0 * 60 }, fallback: "5 小时窗口"),
                    usedPercent: used,
                    remainingPercent: rem,
                    resetAtUnix: pReset,
                    detailText: cd.isEmpty ? "剩余 \(Int(rem.rounded()))%" : "剩余 \(Int(rem.rounded()))% · \(cd)"
                )
            }
            let secondary = codexSecondaryUsed.map { used -> AiSubscriptionQuotaWindow in
                let rem = max(0.0, min(100.0, 100.0 - used))
                let cd = formatResetCountdown(resetAtUnix: sReset, nowUnix: nowUnix)
                return AiSubscriptionQuotaWindow(
                    label: formatWindowLabel(seconds: sWindowMin.map { $0 * 60 }, fallback: "7 天周期"),
                    usedPercent: used,
                    remainingPercent: rem,
                    resetAtUnix: sReset,
                    detailText: cd.isEmpty ? "剩余 \(Int(rem.rounded()))%" : "剩余 \(Int(rem.rounded()))% · \(cd)"
                )
            }
            let headerPlan = lowerMap["x-codex-plan-type"].map(formatPlanLabel) ?? planLabel
            return AiSubscriptionQuotaSnapshot(
                instanceId: instanceId,
                providerName: providerName,
                planLabel: headerPlan,
                accountLabel: accountLabel,
                primaryWindow: primary,
                secondaryWindow: secondary,
                creditsSummary: nil,
                rateLimitSummary: nil,
                sourceDescription: "实时请求响应头",
                statusNote: "已从最近一次响应同步额度",
                fetchedAtUnix: nowUnix
            )
        }

        // 2. Standard OpenAI / Anthropic rate-limit headers
        let remReq = lowerMap["x-ratelimit-remaining-requests"] ?? lowerMap["anthropic-ratelimit-requests-remaining"]
        let limReq = lowerMap["x-ratelimit-limit-requests"] ?? lowerMap["anthropic-ratelimit-requests-limit"]
        let remTok = lowerMap["x-ratelimit-remaining-tokens"] ?? lowerMap["anthropic-ratelimit-tokens-remaining"]
        let limTok = lowerMap["x-ratelimit-limit-tokens"] ?? lowerMap["anthropic-ratelimit-tokens-limit"]

        var rateParts: [String] = []
        var primaryWindow: AiSubscriptionQuotaWindow?
        if let rem = remTok, let lim = limTok, let remVal = Double(rem), let limVal = Double(lim), limVal > 0 {
            let remPct = min(100.0, max(0.0, (remVal / limVal) * 100.0))
            primaryWindow = AiSubscriptionQuotaWindow(
                label: "Token 速率配额",
                usedPercent: 100.0 - remPct,
                remainingPercent: remPct,
                resetAtUnix: nil,
                detailText: "剩余 \(rem) / \(lim)"
            )
            rateParts.append("Token 剩余 \(rem)/\(lim)")
        }
        if let rem = remReq, let lim = limReq {
            rateParts.append("请求剩余 \(rem)/\(lim)")
        }
        guard !rateParts.isEmpty else { return nil }

        return AiSubscriptionQuotaSnapshot(
            instanceId: instanceId,
            providerName: providerName,
            planLabel: planLabel,
            accountLabel: accountLabel,
            primaryWindow: primaryWindow,
            secondaryWindow: nil,
            creditsSummary: nil,
            rateLimitSummary: rateParts.joined(separator: " · "),
            sourceDescription: "API 响应头限流",
            statusNote: "已同步最新接口速率配额",
            fetchedAtUnix: nowUnix
        )
    }
}
