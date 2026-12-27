import javax.inject.Inject

plugins {
    alias(mihonx.plugins.android.library)
    alias(mihonx.plugins.compose)
    alias(mihonx.plugins.spotless)

    alias(libs.plugins.metro)
    alias(libs.plugins.kotlin.serialization)
    alias(libs.plugins.apollo)
}

android {
    namespace = "eu.kanade.tachiyomi.runtime"

    buildFeatures {
        aidl = true
    }

    sourceSets {
        val hostFixtures = layout.settingsDirectory.dir("../../contracts/fixtures/sources").asFile
        getByName("test").kotlin.directories.add(hostFixtures.resolve("kotatsu/parser").path)
        getByName("test").kotlin.directories.add(hostFixtures.resolve("ireader/source").path)
    }

    lint {
        abortOnError = false
    }
}

abstract class CopyNovelRuntimeTask : DefaultTask() {
    @get:InputDirectory
    @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val distDir: DirectoryProperty

    @get:OutputDirectory
    abstract val outputDir: DirectoryProperty

    @get:Inject
    abstract val files: FileSystemOperations

    @TaskAction
    fun copy() {
        files.sync {
            from(distDir)
            into(outputDir.dir("novel-runtime"))
        }
    }
}

val copyNovelRuntime = tasks.register<CopyNovelRuntimeTask>("copyNovelRuntime") {
    distDir.set(layout.settingsDirectory.dir("../../shared/novel-runtime/dist"))
    outputDir.set(layout.buildDirectory.dir("generated/novel-runtime"))
}

androidComponents {
    onVariants { variant ->
        variant.sources.assets?.addGeneratedSourceDirectory(copyNovelRuntime) { it.outputDir }
    }
}

tasks.withType<Test>().configureEach {
    dependsOn(copyNovelRuntime)
    workingDir = layout.settingsDirectory.dir("app").asFile
    val contributorsJson = layout.settingsDirectory.file("../../contracts/contributors.json").asFile.canonicalPath
    systemProperty("yorin.contributors.json", contributorsJson)
    inputs.file(contributorsJson).withPropertyName("contributorsJson")
    systemProperty(
        "novel.runtime.assets",
        layout.buildDirectory.dir("generated/novel-runtime/novel-runtime").get().asFile.absolutePath,
    )
    systemProperty(
        "novel.runtime.dist",
        layout.settingsDirectory.dir("../../shared/novel-runtime/dist").asFile.absolutePath,
    )
    val stremioImportFixtures = layout.settingsDirectory.dir("../../contracts/fixtures/stremio-import").asFile
        .canonicalPath
    systemProperty("yorin.stremioImport.fixtures", stremioImportFixtures)
    inputs.dir(stremioImportFixtures).withPropertyName("stremioImportFixtures")
    val yorinServerFixtures = layout.settingsDirectory.dir("../../contracts/fixtures/yorin-server").asFile
        .canonicalPath
    systemProperty("yorin.yorinServer.fixtures", yorinServerFixtures)
    inputs.dir(yorinServerFixtures).withPropertyName("yorinServerFixtures")
    val sourcesFixtures = layout.settingsDirectory.dir("../../contracts/fixtures/sources").asFile.canonicalPath
    systemProperty("yorin.sourcesFixtures", sourcesFixtures)
    inputs.dir(sourcesFixtures).withPropertyName("sourcesFixtures")
    val sourceShims = layout.settingsDirectory.dir("../../contracts/source-shims").asFile.canonicalPath
    systemProperty("yorin.sourceShims", sourceShims)
    inputs.dir(sourceShims).withPropertyName("sourceShims")
}

kotlin {
    compilerOptions {
        freeCompilerArgs.addAll(
            "-opt-in=androidx.compose.animation.ExperimentalAnimationApi",
            "-opt-in=androidx.compose.animation.graphics.ExperimentalAnimationGraphicsApi",
            "-opt-in=androidx.compose.foundation.ExperimentalFoundationApi",
            "-opt-in=androidx.compose.foundation.layout.ExperimentalLayoutApi",
            "-opt-in=androidx.compose.material3.ExperimentalMaterial3Api",
            "-opt-in=androidx.compose.material3.ExperimentalMaterial3ExpressiveApi",
            "-opt-in=androidx.compose.ui.ExperimentalComposeUiApi",
            "-opt-in=coil3.annotation.ExperimentalCoilApi",
            "-opt-in=kotlinx.coroutines.ExperimentalCoroutinesApi",
            "-opt-in=kotlinx.coroutines.FlowPreview",
            "-opt-in=kotlinx.coroutines.InternalCoroutinesApi",
            "-opt-in=kotlinx.serialization.ExperimentalSerializationApi",
        )
    }
}

dependencies {
    api(projects.i18n)
    api(projects.llama)
    api(projects.icons.customMaterialSymbols)
    api(projects.icons.materialSymbols)
    api(projects.icons.simpleIcons)
    api(projects.core.archive)
    api(projects.core.common)
    api(projects.core.metro)
    api(projects.coreCapabilities)
    api(projects.coreMetadata)
    api(projects.sourceApi)
    api(projects.sourceLocal)
    api(projects.sourceHosts)
    api(projects.data)
    api(projects.dataMedia)
    api(projects.dataNovel)
    api(projects.domain)
    api(projects.featureAccount)
    api(projects.featureSync)
    api(projects.designSystem)
    api(projects.navigation)
    api(projects.presentationWidget)

    api(libs.androidx.activity.compose)
    api(libs.androidx.compose.foundation)
    api(libs.androidx.compose.material3)
    api(libs.androidx.compose.animation)
    api(libs.androidx.compose.animationGraphics)
    api(libs.androidx.compose.uiToolingPreview)
    api(libs.androidx.compose.uiUtil)
    api(libs.androidx.navigationEvent)
    api(libs.androidx.interpolator)
    api(libs.androidx.paging.runtime)
    api(libs.androidx.paging.compose)
    api(libs.kotlin.reflect)
    api(libs.bundles.kotlinx.coroutines)
    api(libs.kotlinx.datetime)

    api(libs.zxing.core)
    api(libs.zxing.android.embedded) {
        exclude(group = "com.google.zxing", module = "core")
    }

    api(libs.androidx.annotation)
    api(libs.androidx.appCompat)
    api(libs.androidx.biometric)
    api(libs.androidx.constraintLayout)
    api(libs.androidx.core)
    api(libs.androidx.coreSplashScreen)
    api(libs.androidx.recyclerView)
    api(libs.androidx.viewPager)
    api(libs.androidx.profileInstaller)
    api(libs.bundles.androidx.lifecycle)
    api(libs.androidx.work)
    api(libs.rxJava)
    api(libs.bundles.okhttp)
    api(libs.okio)
    api(libs.conscrypt)
    api(libs.smbj)
    api(libs.bundles.serialization)
    api(libs.jsoup)

    compileOnly(files("../app/libs/quickjs-kt-android-1.0.18-qjskt.aar"))
    testImplementation("io.github.dokar3:quickjs-kt-jvm:1.0.18")
    api(libs.androidx.webkit)
    api(libs.unifile)
    api(libs.androidx.preference)
    api(libs.injekt)
    api(libs.metro.runtime)
    api(libs.metrox.viewmodel)
    api(libs.metrox.viewmodel.compose)
    api(libs.bundles.coil)
    api("com.google.mlkit:translate:17.0.3")
    api("com.google.mlkit:language-id:17.0.6")
    api("com.google.mlkit:text-recognition:16.0.1")
    api("com.google.mlkit:text-recognition-japanese:16.0.1")
    api("com.google.mlkit:text-recognition-korean:16.0.1")
    api("com.google.mlkit:text-recognition-chinese:16.0.1")
    api("com.google.mlkit:text-recognition-devanagari:16.0.1")
    api(libs.subsamplingScaleImageView) {
        exclude(module = "image-decoder")
    }
    api(libs.image.decoder)
    api(libs.webgpuviewer)
    api(libs.material)
    api(libs.photoView)
    api(libs.directionalViewPager) {
        exclude(group = "androidx.viewpager", module = "viewpager")
    }
    api(libs.composeRichEditor)
    api(libs.aboutLibraries.compose)
    api(libs.bundles.voyager)
    api(libs.composeMaterialMotion)
    api(libs.swipe)
    api(libs.composeWebview)
    api(libs.composeGrid)
    api(libs.reorderable)
    api(libs.bundles.markdown)
    api(libs.materialKolor)
    api(libs.logcat)
    api(libs.bundles.media3)
    api(libs.bundles.shizuku)
    api(libs.stringSimilarity)
    api(libs.apollo)
    api(libs.apollo.adapters)
    api(libs.leakCanary.plumber)

    testImplementation(libs.bundles.test)
    testRuntimeOnly(libs.junit.platform.launcher)
    testImplementation(libs.sqldelight.sqliteDriver)
    testImplementation(libs.sqldelight.async)
    testImplementation(libs.kotlinx.coroutines.test)
}

apollo {
    val schemaBasePath = "src/main/graphql/mihon/graphql"
    service("anilist") {
        packageName.set("mihon.graphql.anilist")
        val srcDir = "$schemaBasePath/anilist"
        srcDir(file(srcDir))
        introspection {
            endpointUrl.set("https://graphql.anilist.co")
            schemaFile.set(file("$srcDir/anilist.graphqls"))
        }
        mapScalarToKotlinString("CountryCode")
    }
    service("kitsu") {
        packageName.set("mihon.graphql.kitsu")
        val srcDir = "$schemaBasePath/kitsu"
        srcDir(file(srcDir))
        introspection {
            headers.put("User-Agent", "Mihon")
            endpointUrl.set("https://kitsu.app/api/graphql")
            schemaFile.set(file("$srcDir/kitsu.graphqls"))
        }
        mapScalarToKotlinString("Date")
        mapScalar("ISO8601DateTime", "kotlin.time.Instant", "com.apollographql.adapter.core.KotlinInstantAdapter")
        mapScalar(
            "Map",
            "kotlin.collections.Map<String, Any?>",
            "mihon.graphql.kitsu.adapter.KitsuMapAdapter",
        )
    }
    service("shikimori") {
        packageName.set("mihon.graphql.shikimori")
        val srcDir = "$schemaBasePath/shikimori"
        srcDir(file(srcDir))
        introspection {
            endpointUrl.set("https://shikimori.io/api/graphql")
            schemaFile.set(file("$srcDir/shikimori.graphqls"))
        }
        mapScalarToKotlinString("ISO8601Date")
    }
    service("suwayomi") {
        packageName.set("mihon.graphql.suwayomi")
        val srcDir = "$schemaBasePath/suwayomi"
        srcDir(file(srcDir))
        introspection {
            endpointUrl.set("http://localhost:4567/api/graphql")
            schemaFile.set(file("$srcDir/suwayomi.graphqls"))
        }
    }
}
