import java.io.FileInputStream
import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The in-place update switch (docs/flutter-rewrite.md section 8, PARITY_PLAN.md "In-place update"). Off (the
// default), every flavor carries ".fdev" and a "(Flutter dev)" label, so a development build installs next to the
// native app. `-Pyorin.inPlace=true` builds the release that replaces it: the frozen ids without a suffix, the native
// app's signing key and a versionCode above the last native build. Phase 4 makes it the default.
val inPlace = providers.gradleProperty("yorin.inPlace").orNull?.toBoolean() ?: false
// -Pyorin.yorinKey=true: a .fdev development build signed with Yorin's own key (apps/android/keystore.properties), so
// it can install and talk to the CloudStream add-on, which accepts only Yorin's signature. The id keeps ".fdev".
val yorinKey = inPlace || (providers.gradleProperty("yorin.yorinKey").orNull?.toBoolean() ?: false)
// apps/android/app/build.gradle.kts: versionCode 96 is the last native release (0.23.3). An update with a lower
// code is refused by Android, so the switch build must continue above it.
val lastNativeVersionCode = 96
// The native app's keystore.properties (git-ignored, never read by agents); without it the native release builds
// were signed with ~/.android/debug.keystore, as this build's "shiori" config below falls back to.
val nativeKeystoreProperties = rootProject.projectDir.resolve("../../android/keystore.properties")

android {
    namespace = "app.yorin.flutter"
    compileSdk = 37 // flutter_local_notifications and androidx.core 1.19 need API 37 (apps/android uses 37 too)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // flutter_local_notifications uses java.time on older Androids.
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        // The frozen id (YOR-7, docs/flutter-rewrite.md section 8). Until the switch release (Phase 4) every build
        // carries the ".fdev" suffix below, so a development build never replaces an installed native Yorin.
        applicationId = "app.yorin"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // The same split as apps/android's -Pshiori.social: `plain` is the public build (app.yorin), `friends` the social
    // one (app.yorin.friends), `nightly` Yorin Nightly (app.yorin.nightly, plain, its own `yorinnightly` link scheme so
    // it never competes with the release app for links). Build with `flutter build apk --flavor plain`,
    // `flutter build apk --flavor friends -t lib/main_friends.dart` or `flutter build apk --flavor nightly
    // --dart-define=YORIN_URL_SCHEME=yorinnightly` (the flavor does not pick the Dart entry point or defines; `-t` and
    // `--dart-define` do). Without -Pyorin.inPlace every id carries ".fdev" (see `inPlace` above).
    flavorDimensions += "social"
    val suffix = if (inPlace) null else ".fdev"
    val devLabel = if (inPlace) "" else " (Flutter dev)"
    // The CloudStream bridge permission is declared only by builds signed with Yorin's key: a debug-signed .fdev build
    // that declared it too would be refused by Android ("duplicate permission") next to an installed native Yorin.
    val bridgePermission =
        if (yorinKey) "app.yorin.cloudstream.permission.BRIDGE" else "app.yorin.fdev.cloudstream.permission.UNUSED"
    defaultConfig.manifestPlaceholders["cloudstreamBridgeDeclared"] = bridgePermission
    productFlavors {
        create("plain") {
            dimension = "social"
            applicationId = "app.yorin"
            applicationIdSuffix = suffix
            manifestPlaceholders["appLabel"] = "Yorin$devLabel"
            manifestPlaceholders["yorinScheme"] = "yorin"
        }
        create("friends") {
            dimension = "social"
            applicationId = "app.yorin.friends"
            applicationIdSuffix = suffix
            manifestPlaceholders["appLabel"] = "Yorin Friends$devLabel"
            manifestPlaceholders["yorinScheme"] = "yorin"
        }
        create("nightly") {
            dimension = "social"
            applicationId = "app.yorin.nightly"
            applicationIdSuffix = suffix
            manifestPlaceholders["appLabel"] = "Yorin Nightly$devLabel"
            manifestPlaceholders["yorinScheme"] = "yorinnightly"
        }
    }

    // The native app's release signing (apps/android/app/build.gradle.kts): CI's environment, then
    // keystore.properties, then the standard debug key its releases have always used. Only the in-place build uses it.
    signingConfigs {
        create("shiori") {
            if (System.getenv("MIHON_GITHUB_RELEASE").toBoolean()) {
                storeFile = file(System.getenv("storeFile"))
                storePassword = System.getenv("storePassword")
                keyAlias = System.getenv("keyAlias")
                keyPassword = System.getenv("keyPassword")
            } else if (nativeKeystoreProperties.exists()) {
                val properties = FileInputStream(nativeKeystoreProperties).use { Properties().apply { load(it) } }
                // Relative to apps/android/app, as the native module's file() resolves it.
                storeFile = nativeKeystoreProperties.parentFile.resolve("app").resolve(properties.getProperty("storeFile"))
                storePassword = properties.getProperty("storePassword")
                keyAlias = properties.getProperty("keyAlias")
                keyPassword = properties.getProperty("keyPassword")
            } else {
                storeFile = file("${System.getProperty("user.home")}/.android/debug.keystore")
                storePassword = "android"
                keyAlias = "androiddebugkey"
                keyPassword = "android"
            }
        }
    }

    buildTypes {
        release {
            // Development builds: debug keys. The in-place build: the native app's key, so Android accepts the update.
            signingConfig = signingConfigs.getByName(if (yorinKey) "shiori" else "debug")
            // Added to Flutter's own R8 rules: -dontobfuscate, as native (apps/android/app/proguard-rules.pro).
            proguardFiles("proguard-rules.pro")
        }
    }
}

// Without Yorin's key the flag would quietly sign with the debug key, which Android and the add-on refuse: fail instead.
if (yorinKey && !inPlace && !System.getenv("MIHON_GITHUB_RELEASE").toBoolean() && !nativeKeystoreProperties.exists()) {
    throw GradleException("-Pyorin.yorinKey needs Yorin's signing key in apps/android/keystore.properties")
}

// An in-place build below the last native versionCode would be refused by every installed phone: fail instead.
// Yorin Nightly counts in yyMMddNN (tools/nightly/version.sh): the last native Nightly published was 26121401.
val lastNativeNightlyVersionCode = 26121401
if (inPlace) {
    val code = flutter.versionCode
    val nightly = gradle.startParameter.taskNames.any { it.contains("Nightly", ignoreCase = true) }
    if (nightly && code <= lastNativeNightlyVersionCode) {
        throw GradleException(
            "-Pyorin.inPlace for Yorin Nightly needs a yyMMddNN build number above $lastNativeNightlyVersionCode " +
                "(the last native Nightly); pubspec.yaml or --build-number has $code",
        )
    }
    if (code <= lastNativeVersionCode) {
        throw GradleException(
            "-Pyorin.inPlace needs a build number above $lastNativeVersionCode (the last native release); " +
                "pubspec.yaml or --build-number has $code",
        )
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

// The build config (Yorin account, TMDB, League), as the Runner's Xcode phase adds it (tool/xcode_dart_defines.sh):
// tool/build_defines.sh turns the iOS app's git-ignored xcconfigs into dart_defines*.local.json, and each key the build
// doesn't already define (a `--dart-define` on the command line wins) joins the `dart-defines` property the Flutter
// Gradle plugin reads when it configures `flutter assemble`. So `flutter build apk` and Android Studio builds have the
// Yorin account without `--dart-define-from-file`. The Friends file is used for `-t lib/main_friends.dart`. Values are
// never printed. On Windows (the PC that tools/remote-build.sh sends Android builds to) the script is skipped, since
// the xcconfigs are only on the Mac: remote-build.sh writes the JSON files on the Mac and copies them into the PC's
// build copy before the build runs.
run {
    val flutterDir = rootProject.projectDir.parentFile
    val script = File(flutterDir, "tool/build_defines.sh")
    if (script.exists() && !System.getProperty("os.name").startsWith("Windows")) {
        try {
            val process = ProcessBuilder("bash", script.absolutePath)
                .redirectOutput(ProcessBuilder.Redirect.DISCARD)
                .redirectError(ProcessBuilder.Redirect.DISCARD)
                .start()
            if (process.waitFor() != 0) logger.warn("tool/build_defines.sh failed; the build has no Yorin account config")
        } catch (e: Exception) {
            logger.warn("tool/build_defines.sh couldn't run: ${e.message}")
        }
    }
    val target = project.findProperty("target")?.toString() ?: ""
    val file = File(flutterDir, if (target.endsWith("main_friends.dart")) "dart_defines.friends.local.json" else "dart_defines.local.json")
    if (file.exists()) {
        @Suppress("UNCHECKED_CAST")
        val defines = groovy.json.JsonSlurper().parse(file) as Map<String, Any?>
        val decoder = Base64.getDecoder()
        val encoder = Base64.getEncoder()
        val entries = (project.findProperty("dart-defines")?.toString() ?: "").split(",").filter { it.isNotEmpty() }.toMutableList()
        val defined = entries.mapNotNull { runCatching { String(decoder.decode(it)).substringBefore("=") }.getOrNull() }.toSet()
        for ((key, value) in defines.toSortedMap()) {
            val text = value?.toString() ?: ""
            if (key in defined || text.isEmpty()) continue
            entries += encoder.encodeToString("$key=$text".toByteArray())
        }
        extra["dart-defines"] = entries.joinToString(",")
    }
    // Loud, not silent: a build without the account says "Accounts aren't set up in this build" and can't sign in.
    val merged = (if (extra.has("dart-defines")) extra["dart-defines"] else project.findProperty("dart-defines"))?.toString() ?: ""
    val hasAccount = merged.split(",").filter { it.isNotEmpty() }.any {
        val entry = runCatching { String(Base64.getDecoder().decode(it)) }.getOrDefault("")
        entry.startsWith("YORIN_ACCOUNT_URL=") && entry.length > "YORIN_ACCOUNT_URL=".length
    }
    if (!hasAccount) logger.warn("No YORIN_ACCOUNT_URL in this build: Yorin account sign-in is off (see apps/flutter/README.md, Build config)")
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    // Custom Tabs for account sign-in (WebAuth.kt); url_launcher_android already brings the same library.
    implementation("androidx.browser:browser:1.9.0")
    // The folder the user picked for downloads, the local source and backups (SafStorage.kt).
    implementation("androidx.documentfile:documentfile:1.0.1")
    // The text recognition plugin declares these as compileOnly: the app brings the scripts it reads (Japanese, Korean,
    // Chinese, Devanagari) for translating comic pages. Bundled, so recognition works offline.
    implementation("com.google.mlkit:text-recognition-chinese:16.0.1")
    implementation("com.google.mlkit:text-recognition-devanagari:16.0.1")
    implementation("com.google.mlkit:text-recognition-japanese:16.0.1")
    implementation("com.google.mlkit:text-recognition-korean:16.0.1")
    // Reads the native app's downloaded episodes (Media3 cache and download index) once, to convert them
    // (LegacyMediaDownloads.kt). The same version as apps/android; the player here is media_kit, not Media3.
    implementation("androidx.media3:media3-exoplayer:1.11.1")
}
