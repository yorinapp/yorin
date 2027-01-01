package mihon.feature.sources

import mihon.feature.managesources.ManagedRef
import mihon.feature.media.aniyomi.AniyomiExtension

/** Aniyomi apk extensions as Browse and the repository pages list them (`SourceKind.ANIME`). */
object AniyomiSources {

    /** One [AvailableSource] per listing; [present] are the packages installed or waiting to be trusted. */
    fun offered(listings: List<AniyomiExtension.Available>, present: Set<String>): List<AvailableSource> =
        listings.map { ext ->
            AvailableSource(
                id = "aniyomi:${ext.pkgName}:${ext.storeUrl}",
                name = ext.name.substringAfter("Aniyomi: "),
                lang = ext.lang,
                runnable = ext.isSupported,
                installed = ext.pkgName in present,
                kind = SourceKind.ANIME,
                repoUrl = ext.storeUrl,
                version = ext.versionName,
                icon = ext.iconUrl.ifBlank { null },
                nsfw = ext.isNsfw,
                origin = SourceOrigin.Aniyomi(ext),
            )
        }

    /** Installed extensions with a newer supported listing in any repository. */
    fun updates(
        listings: List<AniyomiExtension.Available>,
        installed: Collection<AniyomiExtension.Installed>,
    ): List<SourceUpdate> {
        val newest = listings.filter { it.isSupported }.groupBy { it.pkgName }
            .mapValues { (_, all) -> all.maxWith(compareBy({ it.versionCode }, { it.libVersion })) }
        return installed.filter { newest[it.pkgName]?.isNewerThan(it) == true }
            .map { SourceUpdate(ManagedRef.AniyomiExtension(it.pkgName).key, it.name.substringAfter("Aniyomi: ")) }
    }
}
