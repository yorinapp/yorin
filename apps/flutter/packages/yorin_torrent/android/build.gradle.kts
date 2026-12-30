// The Android side of yorin_torrent: no Kotlin, only libyorin_torrent.so (apps/ios/TorrentCore, Rust) packaged as
// jniLibs. Dart loads it with dart:ffi (`DynamicLibrary.open("libyorin_torrent.so")`).
//
// `buildTorrentCore` runs tool/build-android.sh before every build. A missing toolchain (cargo, cargo-ndk) fails the
// build: an APK without the engine hides every torrent, and Torrentio without debrid then lists nothing (this went
// unnoticed in the 16 Dec emulator build). Only `-Pyorin.torrent=false` skips it, on purpose (lanes that only
// analyse); the app then has no torrent engine and says so. See ../README.md.

group = "app.yorin.yorin_torrent"
version = "1.0-SNAPSHOT"

buildscript {
    repositories {
        google()
        mavenCentral()
    }
    dependencies {
        classpath("com.android.tools.build:gradle:9.3.1")
    }
}

rootProject.allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

plugins {
    id("com.android.library")
}

// Where tool/build-android.sh writes (android/build/jniLibs, next to this file). Not `layout.buildDirectory`: the app's
// build script moves every plugin's build directory under apps/flutter/build, so the libraries were built but never
// packaged.
val builtLibs: File = projectDir.resolve("build/jniLibs")

android {
    namespace = "app.yorin.yorin_torrent"
    compileSdk = 36

    defaultConfig {
        minSdk = 24
    }

    sourceSets {
        getByName("main") {
            jniLibs.srcDir(builtLibs)
        }
    }
}

fun toolOnPath(name: String): Boolean {
    val exe = if (System.getProperty("os.name").lowercase().contains("windows")) "$name.exe" else name
    val dirs = (System.getenv("PATH") ?: "").split(File.pathSeparator) +
        listOf("${System.getProperty("user.home")}/.cargo/bin")
    return dirs.any { File(it, exe).exists() }
}

fun cargoOnPath(): Boolean = toolOnPath("cargo")

val buildTorrentCore = tasks.register<Exec>("buildTorrentCore") {
    group = "yorin"
    description = "Builds libyorin_torrent.so for the Android ABIs with cargo-ndk."
    val enabled = (project.findProperty("yorin.torrent") ?: "true") != "false"
    onlyIf {
        if (!enabled) return@onlyIf false
        true
    }
    doFirst {
        if (!cargoOnPath()) {
            throw GradleException(
                "yorin_torrent: cargo not found. Install Rust (rustup.rs) and the Android targets, or pass " +
                    "-Pyorin.torrent=false to build without torrent streaming.",
            )
        }
        if (!toolOnPath("cargo-ndk")) {
            throw GradleException(
                "yorin_torrent: cargo-ndk not found (cargo install cargo-ndk --locked). Pass -Pyorin.torrent=false " +
                    "to build without torrent streaming.",
            )
        }
    }
    workingDir = projectDir
    commandLine("bash", projectDir.resolve("../tool/build-android.sh").path)
    // Only the ABIs the app builds, when Flutter says so (flutter build apk --target-platform android-arm64).
    (project.findProperty("target-platform") as String?)?.let { platforms ->
        val abis = platforms.split(",").mapNotNull {
            when (it.trim()) {
                "android-arm64" -> "arm64-v8a"
                "android-arm" -> "armeabi-v7a"
                "android-x64" -> "x86_64"
                else -> null
            }
        }
        if (abis.isNotEmpty()) environment("YORIN_TORRENT_ABIS", abis.joinToString(" "))
    }
}

tasks.named("preBuild") { dependsOn(buildTorrentCore) }
