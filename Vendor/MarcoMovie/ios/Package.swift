// swift-tools-version: 5.9
// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only
// TaoWork integration note (GPL-3.0-only): added CLibmpv, MarcoNativeBridges and
// MarcoMovieIOS targets/products so the native UIKit app can be embedded as an
// in-app module. Upstream AppDelegate is compiled without @main (see AppDelegate.swift).

import Foundation
import PackageDescription

let packageDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let jsHostExists = FileManager.default.fileExists(
    atPath: packageDir
        .appendingPathComponent("Sources/MarcoIOSCore/Resources/js-host")
        .path
)
let catpawExists = FileManager.default.fileExists(
    atPath: packageDir
        .appendingPathComponent("Sources/MarcoIOSCore/Resources/catpaw")
        .path
)
let shadersExists = FileManager.default.fileExists(
    atPath: packageDir
        .appendingPathComponent("Sources/MarcoIOSCore/Resources/shaders")
        .path
)
let uiSpecExists = FileManager.default.fileExists(
    atPath: packageDir
        .appendingPathComponent("Sources/MarcoIOSCore/Resources/ui-spec")
        .path
)
let mediaBadgesExists = FileManager.default.fileExists(
    atPath: packageDir
        .appendingPathComponent("Sources/MarcoIOSCore/Resources/media_badges")
        .path
)
let resourcesReadmeExists = FileManager.default.fileExists(
    atPath: packageDir
        .appendingPathComponent("Sources/MarcoIOSCore/Resources/README.md")
        .path
)

var coreResources: [Resource] = []
if jsHostExists {
    coreResources.append(.copy("Resources/js-host"))
}
if catpawExists {
    coreResources.append(.copy("Resources/catpaw"))
}
if shadersExists {
    coreResources.append(.copy("Resources/shaders"))
}
if uiSpecExists {
    coreResources.append(.copy("Resources/ui-spec"))
}
if mediaBadgesExists {
    coreResources.append(.copy("Resources/media_badges"))
}

var coreExcludes: [String] = []
if resourcesReadmeExists {
    coreExcludes.append("Resources/README.md")
}

let package = Package(
    name: "MarcoMovieIOS",
    platforms: [
        .macOS(.v13),
        .iOS(.v14),
    ],
    products: [
        .library(
            name: "MarcoIOSCore",
            targets: ["MarcoIOSCore"]
        ),
        .library(
            name: "CLibmpv",
            targets: ["CLibmpv"]
        ),
        .library(
            name: "MarcoNativeBridges",
            targets: ["MarcoNativeBridges"]
        ),
        .library(
            name: "MarcoMovieIOS",
            targets: ["MarcoMovieIOS"]
        ),
    ],
    targets: [
        .target(
            name: "CQuickJS",
            path: "Sources/CQuickJS",
            publicHeadersPath: "include",
            cSettings: [
                .headerSearchPath("."),
                .headerSearchPath("include"),
                .define("_GNU_SOURCE"),
                .define("CONFIG_VERSION", to: "\"ng-0.14.0\""),
                .define("NDEBUG", .when(configuration: .release)),
            ]
        ),
        .target(
            name: "MarcoIOSCore",
            dependencies: ["CQuickJS"],
            path: "Sources/MarcoIOSCore",
            exclude: coreExcludes,
            resources: coreResources
        ),
        .target(
            name: "CLibmpv",
            path: "Sources/CLibmpv",
            publicHeadersPath: "include",
            cSettings: [
                .headerSearchPath("."),
                .headerSearchPath("include"),
            ]
        ),
        .target(
            name: "MarcoNativeBridges",
            dependencies: ["CLibmpv"],
            path: "Sources/MarcoNativeBridges",
            publicHeadersPath: "include",
            cSettings: [
                .headerSearchPath("."),
                .headerSearchPath("include"),
                .headerSearchPath("../CLibmpv/include"),
            ]
        ),
        .target(
            name: "MarcoMovieIOS",
            dependencies: ["MarcoIOSCore", "MarcoNativeBridges"],
            path: "Sources/MarcoMovieIOS",
            resources: [.copy("Resources")]
        ),
        .testTarget(
            name: "MarcoIOSCoreTests",
            dependencies: ["MarcoIOSCore"],
            path: "Tests/MarcoIOSCoreTests"
        ),
    ],
    cLanguageStandard: .gnu11,
    cxxLanguageStandard: .cxx17
)
