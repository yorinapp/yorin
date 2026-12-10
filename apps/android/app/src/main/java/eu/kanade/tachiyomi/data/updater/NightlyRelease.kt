package eu.kanade.tachiyomi.data.updater

import tachiyomi.data.release.GitHubAsset
import tachiyomi.data.release.GithubRelease

/**
 * The Yorin Nightly release convention (docs/nightly.md): tag `nightly-<YYYYMMDD>[-N]` on `yorinapp/yorin-nightly`,
 * carrying `YorinNightly-<versionName>-universal.apk` where the version is `<x.y.z>-nightly.<YYYYMMDD>[.N]`. The
 * versionCode is `yyMMddNN` (NN is the build of the day), so it is read back from the version in the asset name.
 */
object NightlyRelease {

    private val ASSET = Regex("""^YorinNightly-(.+)-universal\.apk$""")
    private val STAMP = Regex("""-nightly\.(\d{2})(\d{2})(\d{2})(\d{2})(?:\.(\d+))?$""")

    /** The versionCode of a nightly [versionName], or null when it isn't one. */
    fun versionCode(versionName: String): Int? {
        val (century, yy, mm, dd, build) = STAMP.find(versionName.trim())?.destructured ?: return null
        val n = build.ifEmpty { "1" }.toIntOrNull() ?: return null
        if (century != "20" || n !in 1..99) return null
        return (yy + mm + dd).toInt() * 100 + n
    }

    /** The version in a universal APK's [assetName], or null for any other asset. */
    fun versionName(assetName: String): String? = ASSET.find(assetName)?.groupValues?.get(1)

    /** The newest published release whose universal APK has a higher versionCode than [installedVersionCode]. */
    fun pick(releases: List<GithubRelease>, installedVersionCode: Int): Triple<GithubRelease, GitHubAsset, String>? =
        releases
            .asSequence()
            .filter { !it.draft }
            .mapNotNull { release ->
                release.assets.firstNotNullOfOrNull { asset ->
                    val version = versionName(asset.name) ?: return@firstNotNullOfOrNull null
                    val code = versionCode(version)?.takeIf { it > installedVersionCode }
                        ?: return@firstNotNullOfOrNull null
                    Triple(release, asset, version) to code
                }
            }
            .maxByOrNull { it.second }
            ?.first
}
