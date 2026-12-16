plugins {
    alias(mihonx.plugins.android.library)
    alias(mihonx.plugins.spotless)

    alias(libs.plugins.kotlin.serialization)
    alias(libs.plugins.sqldelight)
    alias(libs.plugins.metro)
}

android {
    namespace = "tachiyomi.data"

    testOptions {
        unitTests.all {
            // contracts/fixtures/folder-sync, shared with iOS and desktop
            it.systemProperty(
                "yorin.sync.fixtures",
                rootDir.resolve("../../contracts/fixtures/folder-sync").canonicalPath,
            )
            // contracts/fixtures/extension-host, the shared extension host's rules
            val extensionHostFixtures = rootDir.resolve("../../contracts/fixtures/extension-host").canonicalPath
            it.systemProperty("yorin.extensionHost.fixtures", extensionHostFixtures)
            it.inputs.dir(extensionHostFixtures).withPropertyName("extensionHostFixtures")
        }
    }

    sqldelight {
        databases {
            create("Database") {
                packageName.set("tachiyomi.data")
                dialect(libs.sqldelight.sqliteDialect338)
                schemaOutputDirectory.set(project.file("./src/main/sqldelight"))
                generateAsync.set(true)
            }
        }
    }
}

kotlin {
    compilerOptions {
        optIn.add("kotlinx.serialization.ExperimentalSerializationApi")
    }
}

dependencies {
    implementation(projects.sourceApi)
    implementation(projects.domain)
    implementation(projects.featureSync)
    implementation(projects.core.common)
    implementation(projects.core.metro)

    implementation(libs.metro.runtime)
    implementation(libs.kotlinx.serialization.json)
    implementation(libs.kotlinx.serialization.jsonOkio)
    implementation(libs.kotlinx.serialization.protobuf)

    implementation(libs.kotlinx.datetime)

    implementation(libs.androidx.sqlite.bundled)
    implementation(libs.bundles.sqldelight)

    testImplementation(libs.bundles.test)
    testImplementation(libs.kotlinx.coroutines.test)
    testImplementation(libs.sqldelight.sqliteDriver)
    testRuntimeOnly(libs.junit.platform.launcher)
}
