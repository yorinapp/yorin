// swift-tools-version: 5.9

import Foundation
import PackageDescription

// The native app's MangaKit package (apps/ios/Packages/MangaKit), whose `AixRuntime` product runs Aidoku sources.
//
// Flutter builds this package through a symlink (ios/Flutter/ephemeral/Packages/.packages/yorin_aix -> this folder),
// and SwiftPM resolves a relative `path:` from the symlink's location, not this folder's. So the path is computed
// from the manifest's real location: `#filePath` with symlinks resolved, then up to `apps/`.
let manifest = URL(fileURLWithPath: #filePath).resolvingSymlinksInPath()
let apps = manifest
    .deletingLastPathComponent() // apps/flutter/packages/yorin_aix/ios/yorin_aix
    .deletingLastPathComponent() // apps/flutter/packages/yorin_aix/ios
    .deletingLastPathComponent() // apps/flutter/packages/yorin_aix
    .deletingLastPathComponent() // apps/flutter/packages
    .deletingLastPathComponent() // apps/flutter
    .deletingLastPathComponent() // apps
let mangaKit = apps.appendingPathComponent("ios/Packages/MangaKit").path

let package = Package(
    name: "yorin_aix",
    platforms: [
        .iOS("17.0")
    ],
    products: [
        .library(name: "yorin-aix", targets: ["yorin_aix"])
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework"),
        .package(path: mangaKit),
    ],
    targets: [
        .target(
            name: "yorin_aix",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework"),
                .product(name: "AixRuntime", package: "MangaKit"),
                .product(name: "MangaCore", package: "MangaKit"),
                .product(name: "SourceRuntime", package: "MangaKit"),
            ]
        )
    ]
)
