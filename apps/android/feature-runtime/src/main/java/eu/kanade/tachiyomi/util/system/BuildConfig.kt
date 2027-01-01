@file:Suppress("UNUSED", "KotlinConstantConditions")

package eu.kanade.tachiyomi.util.system

import eu.kanade.tachiyomi.data.updater.ShioriRelease
import mihon.app.AppBuildConfig

val updaterEnabled: Boolean
    get() = ShioriRelease.isConfigured(AppBuildConfig.shioriUpdateRepo)

/** False in the plain Shiori build, which ships without a Friends server and so hides every social entry point. */
val friendsConfigured: Boolean
    get() = AppBuildConfig.friendsSupabaseUrl.startsWith("https://") && AppBuildConfig.friendsSupabaseKey.isNotEmpty()

val isDebugBuildType: Boolean
    inline get() = AppBuildConfig.buildType == "debug"

val isNightlyBuildType: Boolean
    inline get() = AppBuildConfig.buildType == "nightly"

val isReleaseBuildType: Boolean
    inline get() = AppBuildConfig.buildType == "release"

val isFossBuildType: Boolean
    inline get() = AppBuildConfig.buildType == "foss"

val isBenchmarkBuildType: Boolean
    inline get() = AppBuildConfig.buildType.contains("nonMinified") || AppBuildConfig.buildType.contains("benchmark")
