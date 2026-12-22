// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only
// Marco Movie iOS — Borderless Monochrome Studio Media Badge Resolver (`media_badges/mono_160`)

import Foundation

/// Canonical category slot for a borderless media specification emblem in the player HUD.
public enum CinemaMediaBadgeSlot: String, Hashable, Sendable {
    case resolution
    case dynamicRange
    case audioCodec
    case audioChannels
    case videoCodec
    case source
    case container
    case fps
}

/// Resolved borderless media badge descriptor mapping a live decoded track parameter (or stream hint)
/// to its official pure-white studio emblem under `media_badges/mono_160/` plus an accessible label.
public struct CinemaMediaBadgeItem: Hashable, Sendable {
    public let slot: CinemaMediaBadgeSlot
    public let id: String
    public let label: String
    /// Relative path inside `media_badges/mono_160/` (e.g. `"Resolution/res_4k.png"`), or `nil` for text-only badges like `"60FPS"`.
    public let monoAssetRelativePath: String?
    /// Indicates premium cinema highlight (4K/8K, Dolby Vision/HDR, Atmos/DTS:X, >=50FPS).
    public let isAccentHighlight: Bool

    public init(
        slot: CinemaMediaBadgeSlot,
        id: String,
        label: String,
        monoAssetRelativePath: String?,
        isAccentHighlight: Bool = false
    ) {
        self.slot = slot
        self.id = id
        self.label = label
        self.monoAssetRelativePath = monoAssetRelativePath
        self.isAccentHighlight = isAccentHighlight
    }
}

/// Resolved ordered set of borderless media emblems for the Cinema Player HUD row.
public struct CinemaResolvedMediaBadges: Hashable, Sendable {
    public let resolution: CinemaMediaBadgeItem?
    public let dynamicRange: CinemaMediaBadgeItem?
    public let audioCodec: CinemaMediaBadgeItem?
    public let audioChannels: CinemaMediaBadgeItem?
    public let videoCodec: CinemaMediaBadgeItem?
    public let source: CinemaMediaBadgeItem?
    public let container: CinemaMediaBadgeItem?
    public let fps: CinemaMediaBadgeItem?

    public init(
        resolution: CinemaMediaBadgeItem? = nil,
        dynamicRange: CinemaMediaBadgeItem? = nil,
        audioCodec: CinemaMediaBadgeItem? = nil,
        audioChannels: CinemaMediaBadgeItem? = nil,
        videoCodec: CinemaMediaBadgeItem? = nil,
        source: CinemaMediaBadgeItem? = nil,
        container: CinemaMediaBadgeItem? = nil,
        fps: CinemaMediaBadgeItem? = nil
    ) {
        self.resolution = resolution
        self.dynamicRange = dynamicRange
        self.audioCodec = audioCodec
        self.audioChannels = audioChannels
        self.videoCodec = videoCodec
        self.source = source
        self.container = container
        self.fps = fps
    }

    public var allItems: [CinemaMediaBadgeItem] {
        [resolution, dynamicRange, audioCodec, audioChannels, videoCodec, source, container, fps]
            .compactMap { $0 }
    }
}

/// Pure-Swift resolver mapping decoded `MediaTrackSpec` + optional line/episode/URL context to
/// Android-parity borderless pure-white `media_badges/mono_160` PNG emblems.
public enum CinemaMediaBadgeResolver {
    public static let bundledMonoRootSubpath = "media_badges/mono_160"

    public static func resolve(
        spec: MediaTrackSpec,
        hintTexts: [String] = [],
        streamURL: URL? = nil
    ) -> CinemaResolvedMediaBadges {
        let resolution = resolveResolution(width: spec.width, height: spec.height)
        let dynamicRange = resolveDynamicRange(spec: spec)
        let audioCodec = resolveAudioCodec(spec: spec)
        let audioChannels = resolveAudioChannels(channels: spec.audioChannels)
        let videoCodec = resolveVideoCodec(rawCodec: spec.videoCodec)
        let source = resolveSource(hintTexts: hintTexts)
        let container = resolveContainer(streamURL: streamURL, hintTexts: hintTexts)
        let fps = resolveFps(fps: spec.fps)

        return CinemaResolvedMediaBadges(
            resolution: resolution,
            dynamicRange: dynamicRange,
            audioCodec: audioCodec,
            audioChannels: audioChannels,
            videoCodec: videoCodec,
            source: source,
            container: container,
            fps: fps
        )
    }

    /// Resolves the on-disk bundle URL for a `mono_160` relative emblem path (e.g. `"Resolution/res_4k.png"`).
    /// Searches `Bundle.main` first (packaged `.app` / `.ipa`) and falls back to `Bundle.module` (SwiftPM tests).
    public static func assetURL(forRelativePath relativePath: String) -> URL? {
        let cleaned = relativePath.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard !cleaned.isEmpty else { return nil }
        let fullRel = "\(bundledMonoRootSubpath)/\(cleaned)"
        let fm = FileManager.default

        var roots: [URL] = []
        if let mainRes = Bundle.main.resourceURL {
            roots.append(mainRes)
        }
        #if SWIFT_PACKAGE
        if let modRes = Bundle.module.resourceURL {
            roots.append(modRes)
        }
        #endif

        for root in roots {
            let candidate = root.appendingPathComponent(fullRel)
            if fm.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    // MARK: - Individual Slot Resolvers

    public static func resolveResolution(width: Int, height: Int) -> CinemaMediaBadgeItem? {
        guard width > 0 || height > 0 else { return nil }
        if width >= 7000 || height >= 4000 {
            return CinemaMediaBadgeItem(
                slot: .resolution,
                id: "res_8k",
                label: "8K UHD",
                monoAssetRelativePath: "Resolution/res_8k.png",
                isAccentHighlight: true
            )
        }
        if width >= 3600 || height >= 2000 {
            return CinemaMediaBadgeItem(
                slot: .resolution,
                id: "res_4k",
                label: "4K UHD",
                monoAssetRelativePath: "Resolution/res_4k.png",
                isAccentHighlight: true
            )
        }
        if width >= 2400 || height >= 1300 {
            return CinemaMediaBadgeItem(
                slot: .resolution,
                id: "res_2k",
                label: "2K QHD",
                monoAssetRelativePath: "Resolution/res_2k.png",
                isAccentHighlight: false
            )
        }
        if width >= 1800 || height >= 1000 {
            return CinemaMediaBadgeItem(
                slot: .resolution,
                id: "res_1080p",
                label: "1080P FHD",
                monoAssetRelativePath: "Resolution/res_1080p.png",
                isAccentHighlight: false
            )
        }
        if width >= 1200 || height >= 680 {
            return CinemaMediaBadgeItem(
                slot: .resolution,
                id: "res_720p",
                label: "720P HD",
                monoAssetRelativePath: "Resolution/res_720p.png",
                isAccentHighlight: false
            )
        }
        return CinemaMediaBadgeItem(
            slot: .resolution,
            id: "res_sd",
            label: "\(height > 0 ? height : width)P SD",
            monoAssetRelativePath: "Resolution/res_sd.png",
            isAccentHighlight: false
        )
    }

    public static func resolveDynamicRange(spec: MediaTrackSpec) -> CinemaMediaBadgeItem? {
        if spec.isDolbyVision {
            return CinemaMediaBadgeItem(
                slot: .dynamicRange,
                id: "dr_dv",
                label: "Dolby Vision",
                monoAssetRelativePath: "Dynamic Range/dr_dv.png",
                isAccentHighlight: true
            )
        }
        if spec.isHdr10Plus {
            return CinemaMediaBadgeItem(
                slot: .dynamicRange,
                id: "dr_hdr10plus",
                label: "HDR10+",
                monoAssetRelativePath: "Dynamic Range/dr_hdr10plus.png",
                isAccentHighlight: true
            )
        }
        if spec.isHdr10 {
            return CinemaMediaBadgeItem(
                slot: .dynamicRange,
                id: "dr_hdr10",
                label: "HDR10",
                monoAssetRelativePath: "Dynamic Range/dr_hdr10.png",
                isAccentHighlight: true
            )
        }
        if spec.isHlg {
            return CinemaMediaBadgeItem(
                slot: .dynamicRange,
                id: "dr_hlg",
                label: "HLG",
                monoAssetRelativePath: "Dynamic Range/dr_hlg.png",
                isAccentHighlight: true
            )
        }
        if spec.isHdr {
            return CinemaMediaBadgeItem(
                slot: .dynamicRange,
                id: "dr_hdr",
                label: "HDR",
                monoAssetRelativePath: "Dynamic Range/dr_hdr.png",
                isAccentHighlight: true
            )
        }
        return nil
    }

    public static func resolveAudioCodec(spec: MediaTrackSpec) -> CinemaMediaBadgeItem? {
        if spec.isAtmos {
            return CinemaMediaBadgeItem(
                slot: .audioCodec,
                id: "aud_atmos",
                label: "Dolby Atmos",
                monoAssetRelativePath: "Audio Codec/aud_atmos.png",
                isAccentHighlight: true
            )
        }
        if spec.isDtsX {
            return CinemaMediaBadgeItem(
                slot: .audioCodec,
                id: "aud_dtsx",
                label: "DTS:X",
                monoAssetRelativePath: "Audio Codec/aud_dtsx.png",
                isAccentHighlight: true
            )
        }
        guard let raw = spec.audioCodec?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty
        else {
            return nil
        }
        let low = raw.lowercased()
        if low.contains("atmos") {
            return CinemaMediaBadgeItem(
                slot: .audioCodec,
                id: "aud_atmos",
                label: "Dolby Atmos",
                monoAssetRelativePath: "Audio Codec/aud_atmos.png",
                isAccentHighlight: true
            )
        }
        if low.contains("dts:x") || low.contains("dts-x") || low.contains("dtsx") {
            return CinemaMediaBadgeItem(
                slot: .audioCodec,
                id: "aud_dtsx",
                label: "DTS:X",
                monoAssetRelativePath: "Audio Codec/aud_dtsx.png",
                isAccentHighlight: true
            )
        }
        if low.contains("truehd") || low.contains("mlp") {
            return CinemaMediaBadgeItem(
                slot: .audioCodec,
                id: "aud_truehd",
                label: "Dolby TrueHD",
                monoAssetRelativePath: "Audio Codec/aud_truehd.png",
                isAccentHighlight: true
            )
        }
        if (low.contains("dts") && (low.contains("ma") || low.contains("master"))) || low.contains("dtshd_ma") {
            return CinemaMediaBadgeItem(
                slot: .audioCodec,
                id: "aud_dtshd_ma",
                label: "DTS-HD MA",
                monoAssetRelativePath: "Audio Codec/aud_dtshd_ma.png",
                isAccentHighlight: true
            )
        }
        if low.contains("dts-hd") || low.contains("dtshd") || low.contains("dts_hd") {
            return CinemaMediaBadgeItem(
                slot: .audioCodec,
                id: "aud_dtshd",
                label: "DTS-HD",
                monoAssetRelativePath: "Audio Codec/aud_dtshd.png",
                isAccentHighlight: false
            )
        }
        if low.contains("dts") || low.contains("dca") {
            return CinemaMediaBadgeItem(
                slot: .audioCodec,
                id: "aud_dts",
                label: "DTS",
                monoAssetRelativePath: "Audio Codec/aud_dts.png",
                isAccentHighlight: false
            )
        }
        if low.contains("eac3") || low.contains("e-ac-3") || low.contains("ec-3")
            || low.contains("dd+") || low.contains("ddp") || low.contains("digital plus")
        {
            return CinemaMediaBadgeItem(
                slot: .audioCodec,
                id: "aud_ddp",
                label: "Dolby Digital Plus",
                monoAssetRelativePath: "Audio Codec/aud_ddp.png",
                isAccentHighlight: false
            )
        }
        if low.contains("ac3") || low.contains("ac-3") || low == "dd" || low.contains("dolby digital") {
            return CinemaMediaBadgeItem(
                slot: .audioCodec,
                id: "aud_dd",
                label: "Dolby Digital",
                monoAssetRelativePath: "Audio Codec/aud_dd.png",
                isAccentHighlight: false
            )
        }
        if low.contains("flac") {
            return CinemaMediaBadgeItem(
                slot: .audioCodec,
                id: "aud_flac",
                label: "FLAC",
                monoAssetRelativePath: "Audio Codec/aud_flac.png",
                isAccentHighlight: false
            )
        }
        if low.contains("lpcm") || low.contains("pcm") {
            return CinemaMediaBadgeItem(
                slot: .audioCodec,
                id: "aud_lpcm",
                label: "LPCM",
                monoAssetRelativePath: "Audio Codec/aud_lpcm.png",
                isAccentHighlight: false
            )
        }
        if low.contains("opus") {
            return CinemaMediaBadgeItem(
                slot: .audioCodec,
                id: "aud_opus",
                label: "Opus",
                monoAssetRelativePath: "Audio Codec/aud_opus.png",
                isAccentHighlight: false
            )
        }
        if low.contains("aac") || low.contains("mp4a") {
            return CinemaMediaBadgeItem(
                slot: .audioCodec,
                id: "aud_aac",
                label: "AAC",
                monoAssetRelativePath: "Audio Codec/aud_aac.png",
                isAccentHighlight: false
            )
        }
        return CinemaMediaBadgeItem(
            slot: .audioCodec,
            id: "aud_custom",
            label: raw.uppercased(),
            monoAssetRelativePath: nil,
            isAccentHighlight: false
        )
    }

    public static func resolveAudioChannels(channels: Int) -> CinemaMediaBadgeItem? {
        if channels >= 8 {
            return CinemaMediaBadgeItem(
                slot: .audioChannels,
                id: "ch_7_1",
                label: "7.1 CH",
                monoAssetRelativePath: "Audio Channels/ch_7_1.png",
                isAccentHighlight: false
            )
        }
        if channels >= 6 {
            return CinemaMediaBadgeItem(
                slot: .audioChannels,
                id: "ch_5_1",
                label: "5.1 CH",
                monoAssetRelativePath: "Audio Channels/ch_5_1.png",
                isAccentHighlight: false
            )
        }
        if channels == 2 {
            return CinemaMediaBadgeItem(
                slot: .audioChannels,
                id: "ch_2_0",
                label: "2.0 CH",
                monoAssetRelativePath: "Audio Channels/ch_2_0.png",
                isAccentHighlight: false
            )
        }
        return nil
    }

    public static func resolveVideoCodec(rawCodec: String?) -> CinemaMediaBadgeItem? {
        guard let raw = rawCodec?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty
        else {
            return nil
        }
        let low = raw.lowercased()
        if low.contains("av1") || low.contains("av01") {
            return CinemaMediaBadgeItem(
                slot: .videoCodec,
                id: "vid_av1",
                label: "AV1",
                monoAssetRelativePath: "Video Codec/vid_av1.png",
                isAccentHighlight: false
            )
        }
        if low.contains("hevc") || low.contains("265") || low.contains("hvc1") || low.contains("hev1") {
            return CinemaMediaBadgeItem(
                slot: .videoCodec,
                id: "vid_hevc",
                label: "H.265 HEVC",
                monoAssetRelativePath: "Video Codec/vid_hevc.png",
                isAccentHighlight: false
            )
        }
        if low.contains("vp9") || low.contains("vp09") {
            return CinemaMediaBadgeItem(
                slot: .videoCodec,
                id: "vid_vp9",
                label: "VP9",
                monoAssetRelativePath: "Video Codec/vid_vp9.png",
                isAccentHighlight: false
            )
        }
        if low.contains("avc") || low.contains("264") {
            return CinemaMediaBadgeItem(
                slot: .videoCodec,
                id: "vid_avc",
                label: "H.264 AVC",
                monoAssetRelativePath: "Video Codec/vid_avc.png",
                isAccentHighlight: false
            )
        }
        return CinemaMediaBadgeItem(
            slot: .videoCodec,
            id: "vid_custom",
            label: raw.uppercased(),
            monoAssetRelativePath: nil,
            isAccentHighlight: false
        )
    }

    public static func resolveSource(hintTexts: [String]) -> CinemaMediaBadgeItem? {
        let joined = hintTexts
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .lowercased()
        guard !joined.isEmpty else { return nil }

        if joined.contains("remux") {
            return CinemaMediaBadgeItem(
                slot: .source,
                id: "src_remux",
                label: "REMUX",
                monoAssetRelativePath: "Source/src_remux.png",
                isAccentHighlight: true
            )
        }
        if joined.contains("blu-ray") || joined.contains("bluray") || joined.contains("bdmv")
            || joined.contains("bdrip") || joined.contains("原盘") || joined.contains("蓝光")
        {
            return CinemaMediaBadgeItem(
                slot: .source,
                id: "src_bluray",
                label: "Blu-ray",
                monoAssetRelativePath: "Source/src_bluray.png",
                isAccentHighlight: false
            )
        }
        if joined.contains("web-dl") || joined.contains("webdl") {
            return CinemaMediaBadgeItem(
                slot: .source,
                id: "src_webdl",
                label: "WEB-DL",
                monoAssetRelativePath: "Source/src_webdl.png",
                isAccentHighlight: false
            )
        }
        if joined.contains("webrip") || joined.contains("web-rip") {
            return CinemaMediaBadgeItem(
                slot: .source,
                id: "src_webrip",
                label: "WEBRip",
                monoAssetRelativePath: "Source/src_webrip.png",
                isAccentHighlight: false
            )
        }
        if joined.contains("hdtv") {
            return CinemaMediaBadgeItem(
                slot: .source,
                id: "src_hdtv",
                label: "HDTV",
                monoAssetRelativePath: "Source/src_hdtv.png",
                isAccentHighlight: false
            )
        }
        return nil
    }

    public static func resolveContainer(streamURL: URL?, hintTexts: [String]) -> CinemaMediaBadgeItem? {
        let ext = streamURL?.pathExtension.lowercased() ?? ""
        if ext == "mkv" {
            return CinemaMediaBadgeItem(
                slot: .container,
                id: "ctr_mkv",
                label: "MKV",
                monoAssetRelativePath: "Container/ctr_mkv.png",
                isAccentHighlight: false
            )
        }
        if ext == "mp4" || ext == "m4v" {
            return CinemaMediaBadgeItem(
                slot: .container,
                id: "ctr_mp4",
                label: "MP4",
                monoAssetRelativePath: "Container/ctr_mp4.png",
                isAccentHighlight: false
            )
        }
        if ext == "ts" || ext == "m2ts" {
            return CinemaMediaBadgeItem(
                slot: .container,
                id: "ctr_ts",
                label: "TS",
                monoAssetRelativePath: "Container/ctr_ts.png",
                isAccentHighlight: false
            )
        }
        if ext == "iso" {
            return CinemaMediaBadgeItem(
                slot: .container,
                id: "ctr_iso",
                label: "ISO",
                monoAssetRelativePath: "Container/ctr_iso.png",
                isAccentHighlight: false
            )
        }
        let joined = hintTexts
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .lowercased()
        if joined.contains(".mkv") {
            return CinemaMediaBadgeItem(
                slot: .container,
                id: "ctr_mkv",
                label: "MKV",
                monoAssetRelativePath: "Container/ctr_mkv.png",
                isAccentHighlight: false
            )
        }
        if joined.contains(".iso") {
            return CinemaMediaBadgeItem(
                slot: .container,
                id: "ctr_iso",
                label: "ISO",
                monoAssetRelativePath: "Container/ctr_iso.png",
                isAccentHighlight: false
            )
        }
        return nil
    }

    public static func resolveFps(fps: Double?) -> CinemaMediaBadgeItem? {
        guard let value = fps, value.isFinite, value >= 10.0 else { return nil }
        let rounded = Int(value.rounded())
        return CinemaMediaBadgeItem(
            slot: .fps,
            id: "fps_\(rounded)",
            label: "\(rounded)FPS",
            monoAssetRelativePath: nil,
            isAccentHighlight: rounded >= 50
        )
    }
}
