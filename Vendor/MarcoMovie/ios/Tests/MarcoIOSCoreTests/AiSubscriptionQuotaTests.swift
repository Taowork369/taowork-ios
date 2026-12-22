// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only
// Marco Movie iOS — Unit Tests for AI Subscription Account Quota Parsing & Countdown Formatting

import Foundation
import XCTest
@testable import MarcoIOSCore

final class AiSubscriptionQuotaTests: XCTestCase {
    func testParseCodexWhamUsagePayloadWithTwoWindowsAndCredits() {
        let now: Int64 = 1_760_000_000
        let json = """
        {
          "plan_type": "plus",
          "email": "cinema@example.com",
          "rate_limit": {
            "allowed": true,
            "limit_reached": false,
            "primary_window": {
              "used_percent": 22.5,
              "limit_window_seconds": 18000,
              "reset_at": \(now + 7500)
            },
            "secondary_window": {
              "used_percent": 40.0,
              "limit_window_seconds": 604800,
              "reset_at": \(now + 172800)
            }
          },
          "credits": {
            "has_credits": true,
            "unlimited": false,
            "balance": "$15.00"
          }
        }
        """
        let snap = AiQuotaService.parseCodexUsagePayload(
            Data(json.utf8),
            instanceId: "codex_1",
            providerName: "ChatGPT (Codex)",
            fallbackAccountLabel: "",
            fallbackPlanLabel: "",
            nowUnix: now
        )
        XCTAssertNotNil(snap)
        XCTAssertEqual(snap?.planLabel, "Plus")
        XCTAssertEqual(snap?.accountLabel, "cinema@example.com")
        XCTAssertEqual(snap?.primaryWindow?.label, "5 小时窗口")
        XCTAssertEqual(snap?.primaryWindow?.usedPercent ?? -1, 22.5, accuracy: 0.01)
        XCTAssertEqual(snap?.primaryWindow?.remainingPercent ?? -1, 77.5, accuracy: 0.01)
        XCTAssertTrue(snap?.primaryWindow?.detailText.contains("2小时5分后重置") == true)
        XCTAssertEqual(snap?.secondaryWindow?.label, "7 天周期")
        XCTAssertEqual(snap?.secondaryWindow?.remainingPercent ?? -1, 60.0, accuracy: 0.01)
        XCTAssertEqual(snap?.creditsSummary, "扩展余额：$15.00")
    }

    func testParseOpenRouterKeyPayload() {
        let json = """
        {
          "data": {
            "label": "sk-or-v1-abc",
            "usage": 3.5,
            "limit": 10.0,
            "limit_remaining": 6.5,
            "is_free_tier": false
          }
        }
        """
        let snap = AiQuotaService.parseOpenRouterKeyPayload(
            Data(json.utf8),
            instanceId: "or_1",
            providerName: "OpenRouter",
            fallbackAccountLabel: ""
        )
        XCTAssertNotNil(snap)
        XCTAssertEqual(snap?.planLabel, "OpenRouter")
        XCTAssertEqual(snap?.primaryWindow?.usedPercent ?? -1, 35.0, accuracy: 0.01)
        XCTAssertEqual(snap?.primaryWindow?.remainingPercent ?? -1, 65.0, accuracy: 0.01)
        XCTAssertTrue(snap?.creditsSummary?.contains("$6.500") == true)
    }

    func testParseCopilotUserPayload() {
        let now: Int64 = 1_760_000_000
        let json = """
        {
          "copilot_plan": "pro",
          "quota_reset_date_utc": "2026-11-01T00:00:00Z",
          "quota_snapshots": {
            "premium_interactions": {
              "entitlement": 300,
              "remaining": 240,
              "percent_remaining": 80.0,
              "unlimited": false
            },
            "chat": {
              "unlimited": true
            }
          }
        }
        """
        let snap = AiQuotaService.parseCopilotUserPayload(
            Data(json.utf8),
            instanceId: "gh_1",
            providerName: "GitHub Copilot",
            fallbackAccountLabel: "octocat",
            nowUnix: now
        )
        XCTAssertNotNil(snap)
        XCTAssertEqual(snap?.planLabel, "Pro")
        XCTAssertEqual(snap?.primaryWindow?.label, "高级请求额度")
        XCTAssertEqual(snap?.primaryWindow?.remainingPercent ?? -1, 80.0, accuracy: 0.01)
        XCTAssertTrue(snap?.primaryWindow?.detailText.contains("240/300") == true)
        XCTAssertEqual(snap?.secondaryWindow?.detailText, "不限次数")
    }

    func testParseDeepSeekBalanceAndHeadersFallback() {
        let dsJson = """
        {
          "is_available": true,
          "balance_infos": [
            { "currency": "CNY", "total_balance": "42.50" }
          ]
        }
        """
        let dsSnap = AiQuotaService.parseDeepSeekBalancePayload(
            Data(dsJson.utf8),
            instanceId: "ds_1",
            providerName: "DeepSeek",
            fallbackAccountLabel: ""
        )
        XCTAssertEqual(dsSnap?.creditsSummary, "可用余额：¥42.50")

        let headerSnap = AiQuotaService.parseQuotaFromResponseHeaders(
            [
                "X-Codex-Primary-Used-Percent": "18",
                "X-Codex-Secondary-Used-Percent": "52",
                "X-Codex-Plan-Type": "pro",
            ],
            instanceId: "codex_hdr",
            providerName: "ChatGPT (Codex)"
        )
        XCTAssertEqual(headerSnap?.planLabel, "Pro")
        XCTAssertEqual(headerSnap?.primaryWindow?.remainingPercent ?? -1, 82.0, accuracy: 0.01)
        XCTAssertEqual(headerSnap?.secondaryWindow?.remainingPercent ?? -1, 48.0, accuracy: 0.01)
    }
}
