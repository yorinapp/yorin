plugins {
    alias(mihonx.plugins.android.library)
    alias(mihonx.plugins.spotless)

    alias(libs.plugins.sqldelight)
    alias(libs.plugins.metro)
}

android {
    namespace = "shiori.data.novel"

    sqldelight {
        databases {
            // Its own file (novel.db), so upstream migrations of the manga database never collide with novel ones
            create("NovelDatabase") {
                packageName.set("shiori.data.novel")
                dialect(libs.sqldelight.sqliteDialect338)
                schemaOutputDirectory.set(project.file("./src/main/sqldelight/databases"))
                verifyMigrations.set(true)
                generateAsync.set(true)
            }
        }
    }
}

dependencies {
    implementation(projects.domain)
    implementation(projects.featureSync)
    implementation(projects.core.metro)

    implementation(libs.metro.runtime)
    implementation(libs.bundles.kotlinx.coroutines)

    implementation(libs.androidx.sqlite.bundled)
    implementation(libs.bundles.sqldelight)

    testImplementation(libs.bundles.test)
    testImplementation(libs.kotlinx.serialization.json)
    testImplementation(libs.kotlinx.coroutines.test)
    testImplementation(libs.sqldelight.sqliteDriver)
    testRuntimeOnly(libs.junit.platform.launcher)
}
