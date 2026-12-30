import org.jetbrains.kotlin.gradle.dsl.JvmTarget

// Hosts for the JVM source formats of docs/sources-everywhere.md, step 4: Kotatsu parser JARs, Shosetsu Lua
// extensions and IReader extensions. Plain JVM (no Android), so the Android app and the shared Kotlin extension
// host (the iOS embedded JVM, Yorin Server) load the same classes. Everything here is written fresh from the
// formats' public APIs and docs; no Kotatsu, Shosetsu or IReader code is copied (contracts/source-shims/README.md).
plugins {
    id("org.jetbrains.kotlin.jvm")
    alias(libs.plugins.kotlin.serialization)
    alias(mihonx.plugins.spotless)
}

java {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
}

kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_17)
    }
}

// The example extensions are fixtures shared by every platform; they compile into this module's tests.
val fixtures = rootDir.resolve("../../contracts/fixtures/sources")
sourceSets {
    test {
        kotlin.srcDir(fixtures.resolve("kotatsu/parser"))
        kotlin.srcDir(fixtures.resolve("ireader/source"))
    }
}

dependencies {
    // What extensions link against at run time: the host provides these, like Mihon's app does for its extensions.
    api(libs.okhttp.core)
    api(libs.jsoup)
    api(libs.kotlinx.coroutines.core)
    // Shosetsu: Lua 5.2 on the JVM (MIT)
    api("org.luaj:luaj-jse:3.0.1")
    // IReader: Ktor on the host's OkHttp client, and Ksoup (both Apache-2.0)
    api("io.ktor:ktor-client-core:3.6.3")
    api("io.ktor:ktor-client-okhttp:3.6.3")
    api("com.fleeksoft.ksoup:ksoup:0.2.6")

    implementation(libs.kotlinx.serialization.json)

    testImplementation(libs.bundles.test)
    testImplementation(libs.kotlinx.coroutines.test)
    testRuntimeOnly(libs.junit.platform.launcher)
}

tasks.withType<Test> {
    useJUnitPlatform()
    systemProperty("yorin.fixtures", fixtures.absolutePath)
    testLogging {
        events("passed", "skipped", "failed")
    }
}
