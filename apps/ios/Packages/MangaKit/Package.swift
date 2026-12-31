// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MangaKit",
    platforms: [.iOS(.v17), .macOS(.v14), .tvOS(.v17)],
    products: [
        .library(name: "MangaCore", targets: ["MangaCore"]),
        .library(name: "SourceShims", targets: ["SourceShims"]),
        .library(name: "SourceRuntime", targets: ["SourceRuntime"]),
        .library(name: "ExtensionRuntime", targets: ["ExtensionRuntime"]),
        .library(name: "MangaData", targets: ["MangaData"]),
        .library(name: "AixRuntime", targets: ["AixRuntime"]),
        .library(name: "MangaSync", targets: ["MangaSync"]),
        .library(name: "MediaCore", targets: ["MediaCore"]),
        .library(name: "MediaRuntime", targets: ["MediaRuntime"]),
        .library(name: "NovelCore", targets: ["NovelCore"]),
        .library(name: "NovelRuntime", targets: ["NovelRuntime"]),
        .library(name: "YorinAccount", targets: ["YorinAccount"]),
        .library(name: "TranslationCore", targets: ["TranslationCore"]),
        .library(name: "TranslationRuntime", targets: ["TranslationRuntime"]),
    ],
    dependencies: [
        .package(url: "https://github.com/scinfu/SwiftSoup.git", from: "2.14.3"),
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.12.0"),
        // WebAssembly interpreter for Aidoku sources. 0.2.x is the last line that supports iOS 17;
        // newer releases need iOS 18.
        .package(url: "https://github.com/swiftwasm/WasmKit.git", .upToNextMinor(from: "0.2.1")),
        // WasmKit 0.2 does not build against swift-system 1.6+ (its `Stat` type clashes), so the
        // resolution is held below that.
        .package(url: "https://github.com/apple/swift-system.git", "1.5.0" ..< "1.6.0"),
    ],
    targets: [
        // Models, the `Source` protocol and source-ID generation.
        .target(name: "MangaCore"),

        // The JS shims of contracts/source-shims for Paperback, Mana, Suwatte, Seanime and IReader (pin-checked copies;
        // apps/ios/scripts/sync-source-shims.sh refreshes them).
        .target(
            name: "SourceShims",
            resources: [
                .copy("Resources/shim-base.js"), .copy("Resources/manga-base.js"), .copy("Resources/paperback-shim.js"),
                .copy("Resources/mana-shim.js"), .copy("Resources/suwatte-shim.js"), .copy("Resources/seanime-shim.js"),
                .copy("Resources/ts-strip.js"), .copy("Resources/ireader-shim.js"), .copy("Resources/shims.sha256"),
            ]
        ),

        // HTTP, HTML, JavaScript, WebView and image-transform services that sources run on, and the ZIP reader.
        .target(
            name: "SourceRuntime",
            dependencies: ["MangaCore", "SwiftSoup"]
        ),

        // Downloadable JavaScript extensions: the JavaScriptCore host API, the `Source` adapter,
        // and the extension repository client. See the extension repo's README for the contract.
        .target(
            name: "ExtensionRuntime",
            dependencies: ["MangaCore", "SourceRuntime", "SwiftSoup", "SourceShims", "NovelRuntime"]
        ),

        // Aidoku sources (`.aix` packages): a WebAssembly host implementing the aidoku-rs ABI, the
        // `Source` adapter, and the source-list client. See README "Aidoku sources".
        .target(
            name: "AixRuntime",
            dependencies: [
                "MangaCore",
                "SourceRuntime",
                "SwiftSoup",
                "WasmKit",
                .product(name: "SystemPackage", package: "swift-system"),
            ]
        ),

        // GRDB schema, migrations and repositories. Reads SourceRuntime's ZIP reader for Paperback backups.
        .target(
            name: "MangaData",
            dependencies: ["MangaCore", "SourceRuntime", .product(name: "GRDB", package: "GRDB.swift")]
        ),

        // Folder sync between devices: each install writes its own file in a shared folder
        // (iCloud Drive works without entitlements) and merges everyone else's. The merge and
        // change tracking live in MangaData (`Sync/`).
        .target(name: "MangaSync", dependencies: ["MangaData"]),

        // Player logic shared with the Android app: subtitle and HLS parsing, skip and progress rules, stream
        // ranking, episode mapping, AniSkip and OpenSubtitles. Foundation only. Tests read the shared fixtures in
        // contracts/fixtures (monorepo root).
        .target(name: "MediaCore"),

        // Translation engine, pure part: segments and placeholders, subtitle files, batches, the LLM prompt and
        // reply, Google free and provider requests, cache keys, book and manga layout. Foundation and CryptoKit
        // only. Contract and tests: contracts/fixtures/translation (docs/translation-engine.md).
        .target(name: "TranslationCore"),

        // Translation engine, the parts that talk to a network: the Online (Google free), My AI key (OpenAI-style,
        // Anthropic, Gemini, DeepL) and on-device backend protocol, the translator (batches, retry once, cache) and the
        // disk cache. Keys are passed in; nothing here stores or logs one.
        .target(name: "TranslationRuntime", dependencies: ["TranslationCore"]),

        // Media (anime) sources: one JavaScriptCore context per source running the extension repo's
        // media prelude (docs/MEDIA-HOST.md there), the `__mediaHost` bridge, and the media repo client.
        // See docs/media-runtime.md. Also the host for Nuvio-format stream plugins (`Nuvio/`).
        .target(
            name: "MediaRuntime",
            dependencies: ["MediaCore", "SourceRuntime", "MangaData", "SwiftSoup", "SourceShims", "NovelRuntime"],
            resources: [
                .copy("Resources/media-prelude.js"), .copy("Resources/media-prelude.sha256"),
                // Nuvio-format plugins (docs/NUVIO_PLUGINS.md): the desktop's prelude and crypto-js 4.2.0, unmodified.
                .copy("Resources/nuvio-prelude.js"), .copy("Resources/crypto-js.js"),
                .copy("Resources/crypto-js.LICENSE"),
                // SkyStream-format plugins (docs/CLOUDSTREAM_SKYSTREAM.md): the desktop's adapter, byte for byte.
                .copy("Resources/skystream.js"),
                // Sora and Hayase shims (contracts/source-shims): the same bytes on every platform, pinned by
                // shims.sha256.
                .copy("Resources/sora-shim.js"), .copy("Resources/hayase-shim.js"), .copy("Resources/shims.sha256"),
            ]
        ),

        // Novels: ids and sync keys (contracts/fixtures/novels/ids.json) and the native EPUB parser (metadata, spine,
        // TOC, chapter list, cover). Reuses the ZIP reader in SourceRuntime.
        .target(name: "NovelCore", dependencies: ["SourceRuntime", "SwiftSoup"]),

        // Novel plugins (LNReader format): one JavaScriptCore context per plugin running shared/novel-runtime's
        // prelude, vendor and runtime scripts, the `__novelHost` bridge, the repo index and the installed store.
        // Resources are copies of shared/novel-runtime/dist (scripts/sync-novel-runtime.sh; a test pins them).
        .target(
            name: "NovelRuntime",
            dependencies: ["MangaCore", "NovelCore", "SourceRuntime", "MangaData", "SourceShims"],
            resources: [.copy("Resources/prelude.js"), .copy("Resources/vendor.js"), .copy("Resources/runtime.js")]
        ),

        // Optional Yorin accounts (both app builds): sign-in (OAuth PKCE, QR sign-in), the session in the Keychain,
        // profile and devices, cloud sync of library, progress and categories, friends, recommendations and the
        // feed. The contract is contracts/fixtures/sync/README.md; the row mapping and merge live in MangaData
        // (`Cloud/`).
        .target(name: "YorinAccount", dependencies: ["MangaData"]),

        // Test helpers shared by the test targets (a URLProtocol stub). Not shipped in the app.
        .target(name: "TestSupport"),

        .testTarget(name: "MangaCoreTests", dependencies: ["MangaCore"]),
        .testTarget(name: "SourceRuntimeTests", dependencies: ["SourceRuntime", "TestSupport"]),
        .testTarget(
            name: "ExtensionRuntimeTests",
            dependencies: ["ExtensionRuntime", "SourceRuntime", "SourceShims", "TestSupport"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(name: "MangaDataTests", dependencies: ["MangaData"]),
        .testTarget(name: "MediaCoreTests", dependencies: ["MediaCore"]),
        .testTarget(
            name: "MediaRuntimeTests",
            dependencies: ["MediaRuntime", "MediaCore", "MangaData", "SourceRuntime", "SourceShims", "TestSupport"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "NovelCoreTests",
            dependencies: ["NovelCore"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "NovelRuntimeTests",
            dependencies: ["NovelRuntime", "NovelCore", "MangaData", "SourceRuntime", "SourceShims", "TestSupport"]
        ),
        // Opt-in: installs and reads real sources from a list given in `YORIN_LIVE_SOURCES`; skipped without it.
        .testTarget(
            name: "LiveSourceTests",
            dependencies: [
                "MangaCore", "SourceRuntime", "ExtensionRuntime", "AixRuntime", "MediaRuntime", "NovelRuntime",
                "MangaData",
            ]
        ),
        .testTarget(name: "MangaSyncTests", dependencies: ["MangaSync", "MangaData"]),
        .testTarget(name: "TranslationCoreTests", dependencies: ["TranslationCore"]),
        .testTarget(name: "TranslationRuntimeTests", dependencies: ["TranslationRuntime", "TranslationCore"]),
        .testTarget(
            name: "YorinAccountTests",
            dependencies: [
                "YorinAccount",
                "MangaData",
                "MangaCore",
                "TestSupport",
                .product(name: "GRDB", package: "GRDB.swift"),
            ]
        ),
        .testTarget(
            name: "AixRuntimeTests",
            dependencies: ["AixRuntime", "SourceRuntime", "TestSupport"],
            resources: [.copy("Fixtures")]
        ),
    ],
    swiftLanguageModes: [.v6]
)
