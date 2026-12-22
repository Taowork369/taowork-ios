// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only
// TaoWork integration adapter (added for in-app embedding; upstream AppDelegate
// remains intact with @main removed). Marked as a modification per GPL-3.0 section 5.

import AVFoundation
import Foundation
import MarcoIOSCore
import UIKit

/// 供 TaoWork 以应用内模块方式启动 Marco Movie 的入口桥。
public enum TaoWorkMMBridge {
    private static var didBootstrap = false

    /// 对应上游 AppDelegate.application(_:didFinishLaunchingWithOptions:) 的必要初始化。
    public static func bootstrap() {
        guard !didBootstrap else { return }
        didBootstrap = true
        configureAudioSession()
        NetworkPathTransitionCoordinator.shared.startMonitoring()
        _ = AppStateStore.shared
    }

    /// 构造 Marco Movie 的根控制器（上游 SceneDelegate 使用的 RootNavigationCoordinator）。
    public static func makeRootViewController() -> UIViewController {
        bootstrap()
        return RootNavigationCoordinator()
    }

    private static func configureAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(
                .playback,
                mode: .moviePlayback,
                options: [.allowAirPlay, .allowBluetoothA2DP]
            )
        } catch {
            // Audio session activation is retried when playback begins.
        }
    }
}
