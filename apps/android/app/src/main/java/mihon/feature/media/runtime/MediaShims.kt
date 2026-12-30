package mihon.feature.media.runtime

import android.content.Context

/**
 * The bundled source shims (`assets/media/`, copies of `contracts/source-shims/`), each checked against its pin
 * before it is evaluated, as [MediaPrelude] is. `scripts/sync-media-prelude.sh` copies the files; a unit test
 * compares [PINS] with the shared `shims.sha256`.
 */
object MediaShims {
    const val SORA_SHA256 = "550ae93f6afe2fbaf2d140a6d1210cb2bc15069c0a88b62e3c7fb514af8748b2"
    const val HAYASE_SHA256 = "292440b6bb160fe9d6221d6d7bc0a5bfd6cd978d3411fe186be807de04c28178"
    const val SORA_ASSET = "media/sora-shim.js"
    const val HAYASE_ASSET = "media/hayase-shim.js"

    /** Shared path in `shims.sha256` to the pin; the asset is `media/<file name>`. */
    val PINS: Map<String, String> = mapOf(
        "sora/sora-shim.js" to SORA_SHA256,
        "hayase/hayase-shim.js" to HAYASE_SHA256,
        "common/shim-base.js" to "ae76f370e6a2e4bb8faa873e48ab003502cd75709031de70f4cf4ad29e409133",
        "common/manga-base.js" to "b7e5d347b700ed918d4131296e9a9283f031a8c55654c625b6b2e6fb2307e988",
        "paperback/paperback-shim.js" to "5182e41d983aea6da45b2ab19573acbe6c741fee7a03c27815f9c65813b62878",
        "mana/mana-shim.js" to "7ba4de98520e74b7374e3bf96a1c873eabeb228eac3a3865b91ff0358fe2d511",
        "suwatte/suwatte-shim.js" to "df91ef00bf273ba4a4c256530d27dd1af8bd2865773efed8b5ea798d922c5ede",
        "seanime/seanime-shim.js" to "bdec615c46f9176ec81ca138aeffd3412968bdfe98ad4e41975f8cbcec6e7ac2",
        "ireader/ireader-shim.js" to "f9e31da0f97a618cc8b7c297954113c16d31e2e8f47f97868f665674ae2b55a1",
    )

    /** Returns [text] if it is the pinned Sora shim, else throws [MediaLoadException]. */
    fun verifiedSora(text: String): String = verified("sora-shim.js", text, SORA_SHA256)

    /** Returns [text] if it is the pinned Hayase shim, else throws [MediaLoadException]. */
    fun verifiedHayase(text: String): String = verified("hayase-shim.js", text, HAYASE_SHA256)

    /** Returns [text] if it is the pinned shim at the shared path [path] (a key of [PINS]), else throws. */
    fun verified(path: String, text: String): String =
        verified(path, text, PINS[path] ?: throw MediaLoadException("$path is not a known shim"))

    fun soraFromAssets(context: Context): String = verifiedSora(read(context, SORA_ASSET))

    fun hayaseFromAssets(context: Context): String = verifiedHayase(read(context, HAYASE_ASSET))

    /** The pinned shim at shared path [path], from the app's assets. */
    fun fromAssets(context: Context, path: String): String =
        verified(path, read(context, "media/" + path.substringAfterLast('/')))

    /**
     * What a Seanime stream or torrent context evaluates after the media prelude: the novel runtime's prelude (its
     * polyfills are only added when missing) and vendor, shim-base, the shim.
     */
    fun seanimeScripts(context: Context): List<Pair<String, String>> = listOf(
        "novel-prelude.js" to mihon.feature.novels.runtime.NovelScripts.fromAssets(context).prelude,
        "vendor.js" to mihon.feature.novels.runtime.NovelScripts.fromAssets(context).vendor,
        "shim-base.js" to fromAssets(context, "common/shim-base.js"),
        "seanime-shim.js" to fromAssets(context, "seanime/seanime-shim.js"),
    )

    private fun read(context: Context, asset: String) =
        context.assets.open(asset).use { it.readBytes().toString(Charsets.UTF_8) }

    private fun verified(name: String, text: String, pin: String): String {
        val actual = MediaPrelude.sha256(text.toByteArray())
        if (actual != pin) throw MediaLoadException("The bundled $name does not match its pin ($actual)")
        return text
    }
}
