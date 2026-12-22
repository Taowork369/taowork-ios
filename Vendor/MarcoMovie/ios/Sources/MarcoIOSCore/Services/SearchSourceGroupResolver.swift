// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only
// Marco Movie iOS — Fixed Search Source Groups, One-Time Single/Multi-Site Scope & Floating Search Gesture Math

import Foundation

// MARK: - Search Source Group & Scope Models

/// User-defined persistent fixed group of searchable sites (e.g. "4K 网盘", "追剧常用").
public struct SearchSourceGroup: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public var name: String
    public var siteKeys: [String]
    public var updatedAtMs: Int64

    public init(
        id: String = UUID().uuidString,
        name: String,
        siteKeys: [String],
        updatedAtMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.id = id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? UUID().uuidString
            : id.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = SearchSourceScopeResolver.normalizeGroupName(name)
        self.siteKeys = SearchSourceScopeResolver.normalizeSiteKeys(siteKeys)
        self.updatedAtMs = updatedAtMs
    }
}

/// Persisted container for fixed search source groups and the currently selected default group id.
public struct SearchSourceGroupState: Codable, Equatable, Sendable {
    public var groups: [SearchSourceGroup]
    public var activeGroupId: String?

    public init(groups: [SearchSourceGroup] = [], activeGroupId: String? = nil) {
        self.groups = groups
        self.activeGroupId = activeGroupId
    }
}

/// Active source scope for a search session:
/// - `.all`: search every currently eligible site
/// - `.fixedGroup(groupId:)`: search sites belonging to a saved fixed group
/// - `.adHoc(siteKeys:)`: one-time single-select (1 key) or multi-select (N keys) without mutating fixed groups
public enum SearchSourceSelectionMode: Codable, Equatable, Hashable, Sendable {
    case all
    case fixedGroup(groupId: String)
    case adHoc(siteKeys: [String])

    public var isOneTimeAdHoc: Bool {
        if case .adHoc(let keys) = self {
            return !keys.isEmpty
        }
        return false
    }

    public var fixedGroupId: String? {
        if case .fixedGroup(let id) = self {
            return id
        }
        return nil
    }
}

/// Discrete outcome for vertical drag interactions on the floating search overlay's grab handle.
public enum FloatingSearchDragOutcome: Equatable, Sendable {
    case expandToFullSearch
    case dismiss
    case settle
}

// MARK: - Pure Swift Scope & Gesture Resolver

public enum SearchSourceScopeResolver {
    public static let maxSavedGroups: Int = 24
    public static let maxGroupNameLength: Int = 24

    public static func normalizeGroupName(_ raw: String) -> String {
        let collapsed = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
        guard !collapsed.isEmpty else { return "未命名分组" }
        if collapsed.count <= maxGroupNameLength {
            return collapsed
        }
        return String(collapsed.prefix(maxGroupNameLength))
    }

    public static func normalizeSiteKeys(_ keys: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        out.reserveCapacity(keys.count)
        for raw in keys {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if seen.insert(trimmed).inserted {
                out.append(trimmed)
            }
        }
        return out
    }

    /// Upserts a fixed source group (creating or updating by `id`) while keeping deterministic bounds.
    public static func upsertGroup(
        _ group: SearchSourceGroup,
        in existing: [SearchSourceGroup]
    ) -> [SearchSourceGroup] {
        let normalized = SearchSourceGroup(
            id: group.id,
            name: group.name,
            siteKeys: group.siteKeys,
            updatedAtMs: group.updatedAtMs
        )
        guard !normalized.siteKeys.isEmpty else { return existing }
        var next = existing
        if let idx = next.firstIndex(where: { $0.id == normalized.id }) {
            next[idx] = normalized
        } else {
            next.append(normalized)
            if next.count > maxSavedGroups {
                next = Array(next.suffix(maxSavedGroups))
            }
        }
        return next
    }

    /// Removes a fixed source group by id and clears `activeGroupId` if it pointed to the removed group.
    public static func deleteGroup(
        id: String,
        from state: SearchSourceGroupState
    ) -> SearchSourceGroupState {
        let filtered = state.groups.filter { $0.id != id }
        let nextActive = (state.activeGroupId == id) ? nil : state.activeGroupId
        return SearchSourceGroupState(groups: filtered, activeGroupId: nextActive)
    }

    /// Resolves the concrete ordered `[CmsSite]` list that should be searched for `mode`.
    /// Falls back safely to `eligibleSites` if a group or ad-hoc list contains zero currently visible sites.
    public static func resolveTargetSites(
        mode: SearchSourceSelectionMode,
        groups: [SearchSourceGroup],
        eligibleSites: [CmsSite]
    ) -> [CmsSite] {
        guard !eligibleSites.isEmpty else { return [] }
        switch mode {
        case .all:
            return eligibleSites
        case .fixedGroup(let groupId):
            guard let group = groups.first(where: { $0.id == groupId }) else {
                return eligibleSites
            }
            let keySet = Set(normalizeSiteKeys(group.siteKeys))
            let matched = eligibleSites.filter { keySet.contains($0.key) }
            return matched.isEmpty ? eligibleSites : matched
        case .adHoc(let siteKeys):
            let keySet = Set(normalizeSiteKeys(siteKeys))
            guard !keySet.isEmpty else { return eligibleSites }
            let matched = eligibleSites.filter { keySet.contains($0.key) }
            return matched.isEmpty ? eligibleSites : matched
        }
    }

    /// Returns the raw matched keys for UI highlight/checkmark rendering (empty means "all").
    public static func effectiveSelectedKeys(
        mode: SearchSourceSelectionMode,
        groups: [SearchSourceGroup],
        eligibleSites: [CmsSite]
    ) -> Set<String> {
        let eligibleKeys = Set(eligibleSites.map(\.key))
        switch mode {
        case .all:
            return eligibleKeys
        case .fixedGroup(let groupId):
            guard let group = groups.first(where: { $0.id == groupId }) else {
                return eligibleKeys
            }
            let matched = Set(normalizeSiteKeys(group.siteKeys)).intersection(eligibleKeys)
            return matched.isEmpty ? eligibleKeys : matched
        case .adHoc(let keys):
            let matched = Set(normalizeSiteKeys(keys)).intersection(eligibleKeys)
            return matched.isEmpty ? eligibleKeys : matched
        }
    }

    /// Produces a compact user-facing scope label suitable for pill chips and headers.
    public static func scopeSummary(
        mode: SearchSourceSelectionMode,
        groups: [SearchSourceGroup],
        eligibleSites: [CmsSite]
    ) -> (badgeTitle: String, isFiltered: Bool, matchedCount: Int) {
        let total = eligibleSites.count
        switch mode {
        case .all:
            return ("全部片源", false, total)
        case .fixedGroup(let groupId):
            guard let group = groups.first(where: { $0.id == groupId }) else {
                return ("全部片源", false, total)
            }
            let keySet = Set(normalizeSiteKeys(group.siteKeys))
            let matched = eligibleSites.filter { keySet.contains($0.key) }
            guard !matched.isEmpty else {
                return ("全部片源", false, total)
            }
            return ("\(group.name) (\(matched.count))", true, matched.count)
        case .adHoc(let siteKeys):
            let keySet = Set(normalizeSiteKeys(siteKeys))
            let matched = eligibleSites.filter { keySet.contains($0.key) }
            guard !matched.isEmpty else {
                return ("全部片源", false, total)
            }
            if matched.count == 1, let only = matched.first {
                return ("单选 · \(only.name)", true, 1)
            }
            return ("单次多选 (\(matched.count))", true, matched.count)
        }
    }

    /// Determines whether releasing the floating search overlay's drag handle expands to full search,
    /// dismisses the overlay, or springs cleanly back to the floating input bar.
    public static func floatingSearchDragDecision(
        translationY: Double,
        velocityY: Double,
        expandThresholdY: Double = -64.0,
        expandVelocityY: Double = -460.0,
        dismissThresholdY: Double = 56.0,
        dismissVelocityY: Double = 420.0
    ) -> FloatingSearchDragOutcome {
        // Strong upward flick or pull beyond threshold promotes cleanly to full SearchViewController
        if translationY <= expandThresholdY || (velocityY <= expandVelocityY && translationY <= -16.0) {
            return .expandToFullSearch
        }
        // Downward pull or flick dismisses the floating search overlay
        if translationY >= dismissThresholdY || (velocityY >= dismissVelocityY && translationY >= 14.0) {
            return .dismiss
        }
        return .settle
    }
}
