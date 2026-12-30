// The Android side of yorin_extensions: runs Mihon extension APKs in ART the way Mihon does
// (docs/flutter-rewrite.md section 5).
//
// The runtime classes extensions link against are Mihon's own Kotlin in apps/android (Apache-2.0), referenced in
// place: `syncMihonSources` copies the listed files into build/ at build time and they compile with this plugin, so
// there is one copy of the source API in the repository. Files that pull in the app's DI (Metro), i18n or
// preferences have small stand-ins under src/main/kotlin/eu/kanade (NetworkHelper, JavaScriptEngine, AppInfo).

import org.jetbrains.kotlin.gradle.dsl.JvmTarget
import org.jetbrains.kotlin.gradle.tasks.KotlinCompile

group = "app.yorin.yorin_extensions"
version = "1.0-SNAPSHOT"

buildscript {
    val kotlinVersion = "2.4.20"
    repositories {
        google()
        mavenCentral()
    }

    dependencies {
        classpath("com.android.tools.build:gradle:9.3.1")
        classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:$kotlinVersion")
        classpath("org.jetbrains.kotlin:kotlin-serialization:$kotlinVersion")
    }
}

// The app resolves this plugin's runtime dependencies with its own repositories, so JitPack (QuickJS, as Mihon's app
// uses it) is added to every project of the build, for that group only.
rootProject.allprojects {
    repositories {
        google()
        mavenCentral()
        maven(url = "https://www.jitpack.io") {
            content { includeGroup("com.github.zhanghai.quickjs-java") }
        }
    }
}

plugins {
    id("com.android.library")
}

apply(plugin = "org.jetbrains.kotlin.plugin.serialization")

/** apps/android, Mihon's sources this plugin compiles in place. */
val mihonRoot: File = projectDir.resolve("../../../../android").canonicalFile

/** The Mihon files the extension runtime needs: the manga source API, its network helpers and the host's rules. */
val mihonMain = listOf(
    "source-api/src/main/kotlin" to listOf(
        "eu/kanade/tachiyomi/source/*.kt",
        "eu/kanade/tachiyomi/source/model/*.kt",
        "eu/kanade/tachiyomi/source/online/*.kt",
        "eu/kanade/tachiyomi/util/JsoupExtensions.kt",
        "eu/kanade/tachiyomi/util/JsonExtensions.kt",
        "eu/kanade/tachiyomi/util/RxExtension.kt",
        // Aniyomi's anime source API and TorrentUtils, which anime extensions link against (the Aniyomi host).
        "eu/kanade/tachiyomi/animesource/**/*.kt",
        "eu/kanade/tachiyomi/torrentutils/**/*.kt",
    ),
    "core/common/src/main/kotlin" to listOf(
        "eu/kanade/tachiyomi/network/AndroidCookieJar.kt",
        "eu/kanade/tachiyomi/network/HttpException.kt",
        "eu/kanade/tachiyomi/network/OkHttpExtensions.kt",
        "eu/kanade/tachiyomi/network/ProgressListener.kt",
        "eu/kanade/tachiyomi/network/ProgressResponseBody.kt",
        "eu/kanade/tachiyomi/network/Requests.kt",
        "eu/kanade/tachiyomi/network/interceptor/RateLimitInterceptor.kt",
        "eu/kanade/tachiyomi/network/interceptor/SpecificHostRateLimitInterceptor.kt",
        "eu/kanade/tachiyomi/network/interceptor/UncaughtExceptionInterceptor.kt",
        "eu/kanade/tachiyomi/network/interceptor/UserAgentInterceptor.kt",
        // The WebView that solves a Cloudflare challenge (CloudflareInterceptor, a stand-in in src/main/kotlin).
        "eu/kanade/tachiyomi/util/system/DeviceUtil.kt",
        "eu/kanade/tachiyomi/util/system/WebViewUtil.kt",
        "mihon/core/common/extensions/JsonObject.kt",
        "tachiyomi/core/common/util/lang/RxCoroutineBridge.kt",
        "tachiyomi/core/common/util/system/LogcatExtensions.kt",
    ),
    "domain/src/main/java" to listOf(
        "eu/kanade/tachiyomi/extension/model/Extension.kt",
        "mihon/domain/extension/model/ContentWarning.kt",
        "mihon/domain/extension/model/ExtensionStore.kt",
        "tachiyomi/domain/source/model/StubSource.kt",
    ),
    // The plain-JVM source hosts of step 4 (Kotatsu, Shosetsu, IReader; apps/android/source-hosts): compiled in place too.
    // `ExtensionClassLoader` is the JVM host's URLClassLoader: Android loads dex through hosted/DexLoaders.kt instead, and
    // src/main/kotlin/app/yorin/sourcehosts/ExtensionClassLoader.kt stands in for the name the other files mention.
    "source-hosts/src/main/kotlin" to listOf("**/*.kt"),
    "data/src/main/java" to listOf(
        "mihon/data/extension/host/ExtensionFamily.kt",
        "mihon/data/extension/host/ExtensionIndex.kt",
        "mihon/data/extension/host/ExtensionSupport.kt",
        "mihon/data/extension/host/FilterJson.kt",
        "mihon/data/extension/host/RepoRedirects.kt",
        "mihon/data/extension/model/*.kt",
    ),
)

/** Mihon's own test of the shared host rules, run against contracts/fixtures/extension-host. */
val mihonTest = listOf(
    "data/src/test/java" to listOf("mihon/data/extension/host/ExtensionHostFixturesTest.kt"),
)

/**
 * D8 over the Kotatsu bridge package of the compiled sources (`app.yorin.sourcehosts.kotatsu.bridge`): a small dex the
 * app ships as the asset `yorin_sources/classes.dex`, defined again on the loader of a user's parsers file so the bridge
 * links against the API classes that file brings (contracts/source-shims/README.md, Kotatsu). Android cannot define
 * classes from bytes the way the JVM host's `ExtensionClassLoader` does.
 */
abstract class KotatsuBridgeDex : DefaultTask() {
    @get:Inject abstract val exec: ExecOperations

    @get:InputDirectory
    @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val classes: DirectoryProperty

    @get:InputFiles
    @get:Classpath
    abstract val d8: ConfigurableFileCollection

    @get:InputFiles
    @get:Classpath
    abstract val platform: ConfigurableFileCollection

    @get:OutputDirectory abstract val outputDir: DirectoryProperty

    @TaskAction
    fun dex() {
        val bridge = classes.get().asFileTree.matching { include("app/yorin/sourcehosts/kotatsu/bridge/**/*.class") }.files
        check(bridge.isNotEmpty()) { "the Kotatsu bridge classes are not in ${classes.get().asFile}" }
        val out = outputDir.get().asFile.resolve("yorin_sources")
        out.deleteRecursively()
        out.mkdirs()
        exec.javaexec {
            classpath(d8)
            mainClass.set("com.android.tools.r8.D8")
            val arguments = mutableListOf("--release", "--min-api", "24", "--output", out.path, "--classpath", classes.get().asFile.path)
            platform.files.forEach { arguments += listOf("--lib", it.path) }
            arguments += bridge.map { it.path }.sorted()
            args(arguments)
        }
    }
}

abstract class SyncMihonSources : DefaultTask() {
    @get:Inject abstract val files: FileSystemOperations

    @get:InputFiles
    @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val sources: ConfigurableFileCollection

    @get:OutputDirectory abstract val outputDir: DirectoryProperty

    @TaskAction
    fun sync() {
        files.sync {
            from(sources)
            into(outputDir)
        }
    }
}

fun registerMihonSync(name: String, roots: List<Pair<String, List<String>>>) =
    tasks.register<SyncMihonSources>(name) {
        check(mihonRoot.resolve("source-api").isDirectory) { "Mihon's sources are not at $mihonRoot (apps/android)" }
        for ((dir, patterns) in roots) {
            sources.from(fileTree(mihonRoot.resolve(dir)) { include(patterns); exclude("app/yorin/sourcehosts/ExtensionClassLoader.kt") })
        }
        outputDir.set(layout.buildDirectory.dir("generated/mihon/$name"))
    }

val syncMihonMain = registerMihonSync("syncMihonMain", mihonMain)
val syncMihonTest = registerMihonSync("syncMihonTest", mihonTest)

// libyorin_aidoku_jni.so (apps/android/aidoku-core, Rust, on the desktop's yorin-aidoku crate): the Aidoku engine, built
// like the native app's by aidoku-core/build-android.sh and packaged as jniLibs. `buildAidokuCore` runs before every
// build; a missing toolchain fails it (an APK without the engine would silently lose Aidoku). `-Pyorin.torrent=false`
// skips it, on purpose, for lanes that only analyse: Aidoku sources then say they are unavailable.
val aidokuLibs: File = projectDir.resolve("build/aidokuLibs")

android {
    namespace = "app.yorin.yorin_extensions"

    compileSdk = 36

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    sourceSets {
        getByName("main") {
            java.srcDirs("src/main/kotlin")
            jniLibs.srcDir(aidokuLibs)
        }
        getByName("test") {
            java.srcDirs("src/test/kotlin")
        }
    }

    defaultConfig {
        minSdk = 24
        consumerProguardFiles("consumer-rules.pro")
    }

    testOptions {
        unitTests {
            isReturnDefaultValues = true
            all {
                it.useJUnitPlatform()
                val fixtures = mihonRoot.resolve("../../contracts/fixtures/extension-host").canonicalPath
                it.systemProperty("yorin.extensionHost.fixtures", fixtures)
                it.inputs.dir(fixtures).withPropertyName("extensionHostFixtures")
                val sources = mihonRoot.resolve("../../contracts/fixtures/sources/tsundoku").canonicalPath
                it.systemProperty("yorin.sourcesFixtures", sources)
                it.inputs.dir(sources).withPropertyName("tsundokuFixtures")
                it.testLogging {
                    events("passed", "skipped", "failed")
                    exceptionFormat = org.gradle.api.tasks.testing.logging.TestExceptionFormat.FULL
                }
            }
        }
    }
}

val d8Tool by configurations.creating
dependencies { d8Tool("com.android.tools:r8:9.6.2") }

androidComponents {
    onVariants { variant ->
        val cap = variant.name.replaceFirstChar { it.uppercase() }
        val bridgeDex = tasks.register<KotatsuBridgeDex>("kotatsuBridgeDex$cap") {
            classes.set(tasks.named<KotlinCompile>("compile${cap}Kotlin").flatMap { it.destinationDirectory })
            d8.from(d8Tool)
            platform.from(androidComponents.sdkComponents.bootClasspath)
            outputDir.set(layout.buildDirectory.dir("generated/kotatsuBridge/${variant.name}"))
        }
        variant.sources.assets?.addGeneratedSourceDirectory(bridgeDex, KotatsuBridgeDex::outputDir)
        variant.sources.java?.addGeneratedSourceDirectory(syncMihonMain, SyncMihonSources::outputDir)
        (variant as? com.android.build.api.variant.HasUnitTest)?.unitTest?.sources?.java?.addGeneratedSourceDirectory(syncMihonTest, SyncMihonSources::outputDir)
    }
}

tasks.withType<KotlinCompile>().configureEach {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_17)
        freeCompilerArgs.addAll(
            "-opt-in=kotlinx.coroutines.ExperimentalCoroutinesApi",
            "-opt-in=kotlinx.serialization.ExperimentalSerializationApi",
            // The Kotatsu bridge is dexed on its own at build time: no invokedynamic lambdas to desugar there.
            "-Xlambdas=class",
            "-Xsam-conversions=class",
        )
    }
}

// Versions as apps/android/gradle/libs.versions.toml. These are `api`: extensions link against them through the
// app's class loader, so they must be in the APK whether or not Yorin's own code uses them.
dependencies {
    api("org.jetbrains.kotlinx:kotlinx-coroutines-core:1.11.0")
    api("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.11.0")
    api("org.jetbrains.kotlinx:kotlinx-serialization-json:1.12.0")
    api("org.jetbrains.kotlinx:kotlinx-serialization-json-okio:1.12.0")
    api("org.jetbrains.kotlinx:kotlinx-serialization-protobuf:1.12.0")
    // Mihon has 5.5.1, whose AAR metadata asks for compile SDK 37; Flutter apps compile against 36 for now.
    api("com.squareup.okhttp3:okhttp:5.3.2")
    // The rest of what native's core/common exposes to extensions (core/common/build.gradle.kts `api`): Keiyoushi's
    // client builder links okhttp3.brotli.BrotliInterceptor, others use DNS over HTTPS and the logging interceptor.
    api("com.squareup.okhttp3:okhttp-brotli:5.3.2")
    api("com.squareup.okhttp3:okhttp-dnsoverhttps:5.3.2")
    api("com.squareup.okhttp3:logging-interceptor:5.3.2")
    api("com.squareup.okhttp3:okhttp-zstd:5.3.2")
    api("com.squareup.okio:okio:3.18.2")
    api("org.jsoup:jsoup:1.24.1")
    api("io.reactivex:rxjava:1.3.8")
    api("uy.kohesive.injekt:injekt-core:1.16.1")
    api("androidx.preference:preference-ktx:1.2.1")
    // CloudflareInterceptor's WebView (isolated-world message listener, user agent metadata).
    api("androidx.webkit:webkit:1.18.0")
    api("androidx.core:core-ktx:1.17.0")
    // Aniyomi's HttpServer (anime extensions subclass it) and the logging its source API uses.
    api("org.nanohttpd:nanohttpd:2.3.1")
    api("com.squareup.logcat:logcat:0.4")
    api("com.github.zhanghai.quickjs-java:quickjs-android:547f5b1597")
    // The step 4 source hosts (apps/android/source-hosts): Shosetsu's Lua on luaj (MIT), IReader's Ktor on the app's OkHttp
    // client and Ksoup (Apache-2.0). Versions as source-hosts/build.gradle.kts.
    api("org.luaj:luaj-jse:3.0.1")
    api("io.ktor:ktor-client-core:3.6.3")
    api("io.ktor:ktor-client-okhttp:3.6.3")
    api("com.fleeksoft.ksoup:ksoup:0.2.6")
    // FilterList's @Stable, without the Compose runtime.
    implementation("androidx.compose.runtime:runtime-annotation:1.13.0-rc01")

    testImplementation("org.junit.jupiter:junit-jupiter:6.1.3")
    testImplementation("io.kotest:kotest-assertions-core:6.2.6")
    testImplementation("org.jetbrains.kotlin:kotlin-test")
    testRuntimeOnly("org.junit.platform:junit-platform-launcher")
}

val buildAidokuCore = tasks.register<Exec>("buildAidokuCore") {
    group = "yorin"
    description = "Builds libyorin_aidoku_jni.so for the Android ABIs (apps/android/aidoku-core)."
    val enabled = (project.findProperty("yorin.torrent") ?: "true") != "false"
    onlyIf { enabled }
    val script = mihonRoot.resolve("aidoku-core/build-android.sh")
    inputs.files(
        mihonRoot.resolve("aidoku-core/Cargo.toml"),
        mihonRoot.resolve("aidoku-core/Cargo.lock"),
        script,
    )
    inputs.dir(mihonRoot.resolve("aidoku-core/src"))
    for (crate in listOf("yorin-aidoku", "yorin-html", "yorin-net")) {
        inputs.dir(mihonRoot.resolve("../desktop/crates/$crate/src"))
        inputs.file(mihonRoot.resolve("../desktop/crates/$crate/Cargo.toml"))
    }
    outputs.dir(aidokuLibs)
    val abis = ((project.findProperty("target-platform") as String?)?.split(",")?.mapNotNull {
        when (it.trim()) {
            "android-arm64" -> "arm64-v8a"
            "android-arm" -> "armeabi-v7a"
            "android-x64" -> "x86_64"
            else -> null
        }
    } ?: emptyList()).ifEmpty { listOf("arm64-v8a", "armeabi-v7a", "x86_64") }
    doFirst {
        val exe = if (System.getProperty("os.name").lowercase().contains("windows")) "cargo.exe" else "cargo"
        val dirs = (System.getenv("PATH") ?: "").split(File.pathSeparator) + listOf("${System.getProperty("user.home")}/.cargo/bin")
        if (dirs.none { File(it, exe).exists() }) {
            throw GradleException(
                "yorin_extensions: cargo not found. Install Rust (rustup.rs) and the Android targets, or pass " +
                    "-Pyorin.torrent=false to build without the Aidoku engine.",
            )
        }
    }
    commandLine(listOf("bash", script.path, aidokuLibs.path) + abis)
}

tasks.named("preBuild") { dependsOn(buildAidokuCore) }
