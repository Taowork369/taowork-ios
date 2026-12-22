// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only
// Marco Movie iOS — Regression Tests for Borderless Monochrome Player Media Badges (`media_badges/mono_160`)

import Foundation
import XCTest
@testable import MarcoIOSCore

final class CinemaMediaBadgeResolverTests: XCTestCase {
    func testFullCinema4KDolbyVisionAtmosRemuxMkvResolution() {
        let spec = MediaTrackSpec(
            width: 3840,
            height: 2160,
            videoCodec: "HEVC",
            isDolbyVision: true,
            audioCodec: "TrueHD",
            isAtmos: true,
            audioChannels: 8,
            fps: 23.976
        )
        let resolved = CinemaMediaBadgeResolver.resolve(
            spec: spec,
            hintTexts: ["4K 原盘 REMUX 线路", "第01集"],
            streamURL: URL(fileURLWithPath: "/tmp/movie.2160p.mkv")
        )

        XCTAssertEqual(resolved.resolution?.id, "res_4k")
        XCTAssertEqual(resolved.resolution?.monoAssetRelativePath, "Resolution/res_4k.png")
        XCTAssertEqual(resolved.dynamicRange?.id, "dr_dv")
        XCTAssertEqual(resolved.dynamicRange?.monoAssetRelativePath, "Dynamic Range/dr_dv.png")
        XCTAssertEqual(resolved.audioCodec?.id, "aud_atmos")
        XCTAssertEqual(resolved.audioCodec?.monoAssetRelativePath, "Audio Codec/aud_atmos.png")
        XCTAssertEqual(resolved.audioChannels?.id, "ch_7_1")
        XCTAssertEqual(resolved.audioChannels?.monoAssetRelativePath, "Audio Channels/ch_7_1.png")
        XCTAssertEqual(resolved.videoCodec?.id, "vid_hevc")
        XCTAssertEqual(resolved.videoCodec?.monoAssetRelativePath, "Video Codec/vid_hevc.png")
        XCTAssertEqual(resolved.source?.id, "src_remux")
        XCTAssertEqual(resolved.source?.monoAssetRelativePath, "Source/src_remux.png")
        XCTAssertEqual(resolved.container?.id, "ctr_mkv")
        XCTAssertEqual(resolved.container?.monoAssetRelativePath, "Container/ctr_mkv.png")
        XCTAssertEqual(resolved.fps?.label, "24FPS")
        XCTAssertNil(resolved.fps?.monoAssetRelativePath)
    }

    func testAudioAndVideoCodecVariantsMapping() {
        let cases: [(MediaTrackSpec, String, String, String, String)] = [
            (
                MediaTrackSpec(width: 7680, height: 4320, videoCodec: "av01", isHdr10Plus: true, audioCodec: "DTS-HD MA", audioChannels: 6, fps: 60),
                "Resolution/res_8k.png",
                "Dynamic Range/dr_hdr10plus.png",
                "Audio Codec/aud_dtshd_ma.png",
                "Video Codec/vid_av1.png"
            ),
            (
                MediaTrackSpec(width: 1920, height: 1080, videoCodec: "H.264", isHdr10: true, audioCodec: "EAC3", audioChannels: 6),
                "Resolution/res_1080p.png",
                "Dynamic Range/dr_hdr10.png",
                "Audio Codec/aud_ddp.png",
                "Video Codec/vid_avc.png"
            ),
            (
                MediaTrackSpec(width: 1280, height: 720, videoCodec: "VP9", isHlg: true, audioCodec: "Opus", audioChannels: 2),
                "Resolution/res_720p.png",
                "Dynamic Range/dr_hlg.png",
                "Audio Codec/aud_opus.png",
                "Video Codec/vid_vp9.png"
            ),
        ]
        for (spec, expectedRes, expectedDr, expectedAud, expectedVid) in cases {
            let resolved = CinemaMediaBadgeResolver.resolve(spec: spec)
            XCTAssertEqual(resolved.resolution?.monoAssetRelativePath, expectedRes)
            XCTAssertEqual(resolved.dynamicRange?.monoAssetRelativePath, expectedDr)
            XCTAssertEqual(resolved.audioCodec?.monoAssetRelativePath, expectedAud)
            XCTAssertEqual(resolved.videoCodec?.monoAssetRelativePath, expectedVid)
        }
    }

    func testBundledMono160AssetsExistInModuleResources() {
        let requiredPaths = [
            "Resolution/res_8k.png",
            "Resolution/res_4k.png",
            "Resolution/res_2k.png",
            "Resolution/res_1080p.png",
            "Resolution/res_720p.png",
            "Resolution/res_sd.png",
            "Dynamic Range/dr_dv.png",
            "Dynamic Range/dr_hdr10plus.png",
            "Dynamic Range/dr_hdr10.png",
            "Dynamic Range/dr_hlg.png",
            "Dynamic Range/dr_hdr.png",
            "Audio Codec/aud_atmos.png",
            "Audio Codec/aud_dtsx.png",
            "Audio Codec/aud_truehd.png",
            "Audio Codec/aud_dtshd_ma.png",
            "Audio Codec/aud_ddp.png",
            "Audio Codec/aud_dd.png",
            "Audio Codec/aud_aac.png",
            "Audio Channels/ch_7_1.png",
            "Audio Channels/ch_5_1.png",
            "Audio Channels/ch_2_0.png",
            "Video Codec/vid_av1.png",
            "Video Codec/vid_hevc.png",
            "Video Codec/vid_avc.png",
            "Video Codec/vid_vp9.png",
            "Source/src_remux.png",
            "Source/src_bluray.png",
            "Source/src_webdl.png",
            "Container/ctr_mkv.png",
            "Container/ctr_mp4.png",
        ]
        for relPath in requiredPaths {
            let url = CinemaMediaBadgeResolver.assetURL(forRelativePath: relPath)
            XCTAssertNotNil(url, "Bundled mono_160 media badge asset must exist: \(relPath)")
        }
    }
}
