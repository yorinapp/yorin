// swift-tools-version: 5.9
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "yorin_extensions",
    platforms: [
        .iOS("17.0")
    ],
    products: [
        .library(name: "yorin-extensions", targets: ["yorin_extensions"])
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework")
    ],
    targets: [
        .target(
            name: "yorin_extensions",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework")
            ],
            resources: [
                // If your plugin requires a privacy manifest, for example if it uses any required
                // reason APIs, update the PrivacyInfo.xcprivacy file to describe your plugin's
                // privacy impact, and then uncomment these lines. For more information, see
                // https://developer.apple.com/documentation/bundleresources/privacy_manifest_files
                // .process("PrivacyInfo.xcprivacy"),

                // If you have other resources that need to be bundled with your plugin, refer to
                // the following instructions to add them:
                // https://developer.apple.com/documentation/xcode/bundling-resources-with-a-swift-package
            ],
            // Native/ links MangaKit's own LocalRuntimeManifest.swift and ZipArchive.swift (the runtime download's
            // checks and unpacking); ZipArchive inflates with zlib.
            linkerSettings: [.linkedLibrary("z")]
        )
    ]
)
