plugins {
    alias(mihonx.plugins.android.library)
    alias(mihonx.plugins.spotless)

    alias(libs.plugins.kotlin.serialization)
}

android {
    namespace = "yorin.sync"

    testOptions {
        unitTests.all {
            // contracts/fixtures/folder-sync, shared with iOS and desktop
            it.systemProperty(
                "yorin.sync.fixtures",
                rootDir.resolve("../../contracts/fixtures/folder-sync").canonicalPath,
            )
        }
    }
}

dependencies {
    implementation(libs.kotlinx.serialization.json)
    // The database side shared by the manga and media stores: raw SQL over a SqlDriver
    api(libs.sqldelight.coroutines)

    testImplementation(libs.bundles.test)
    testImplementation(libs.kotlinx.coroutines.core)
    testRuntimeOnly(libs.junit.platform.launcher)
}
