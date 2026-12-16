package mihon.data.extension.host

/**
 * The two kinds of extensions: Mihon's manga extensions and Aniyomi's anime extensions. They share the repository
 * formats, the signer check and the installer; their manifest keys, lib versions and source APIs differ. Golden
 * cases in `contracts/fixtures/extension-host` (`support-check.json` familyCases, `repo-index.json` families).
 */
enum class ExtensionFamily(val code: String) {
    MANGA("manga"),
    ANIME("anime"),
    ;

    /** The manifest names this kind of extension uses. */
    val keys: Keys get() = if (this == ANIME) Keys.ANIME else Keys.MANGA

    class Keys(
        val feature: String,
        val sourceClass: String,
        val nsfw: String,
        val name: String,
        val extensionLib: String,
        val contentWarning: String,
        val labelPrefix: String,
    ) {
        companion object {
            val MANGA = Keys(
                feature = "tachiyomi.extension",
                sourceClass = "tachiyomi.extension.class",
                nsfw = "tachiyomi.extension.nsfw",
                name = "tachiyomix.name",
                extensionLib = "tachiyomix.extensionLib",
                contentWarning = "tachiyomix.contentWarning",
                labelPrefix = "Tachiyomi: ",
            )
            val ANIME = Keys(
                feature = "tachiyomi.animeextension",
                sourceClass = "tachiyomi.animeextension.class",
                nsfw = "tachiyomi.animeextension.nsfw",
                name = "aniyomix.name",
                extensionLib = "aniyomix.extensionLib",
                contentWarning = "aniyomix.contentWarning",
                labelPrefix = "Aniyomi: ",
            )
        }
    }

    companion object {
        /** Aniyomi's extensions live under this package; Mihon's under `eu.kanade.tachiyomi.extension.`. */
        const val ANIME_PACKAGE_PREFIX = "eu.kanade.tachiyomi.animeextension."

        /**
         * The kind of an extension a repository lists: Aniyomi's package prefix, or its lib version (Aniyomi counts
         * 12 to 17, Mihon 1.2 to 1.6).
         */
        fun of(pkgName: String, libVersion: Double): ExtensionFamily =
            if (pkgName.startsWith(ANIME_PACKAGE_PREFIX) || libVersion >= 10.0) ANIME else MANGA

        /**
         * The kind of an installed package from its `<uses-feature>` names: manga when it has Mihon's (even with
         * both), anime when it has Aniyomi's, null when it is not an extension.
         */
        fun ofFeatures(features: Collection<String>): ExtensionFamily? = when {
            Keys.MANGA.feature in features -> MANGA
            Keys.ANIME.feature in features -> ANIME
            else -> null
        }
    }
}
