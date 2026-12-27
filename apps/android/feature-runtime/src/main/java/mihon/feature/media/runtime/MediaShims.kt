package mihon.feature.media.runtime

import android.content.Context
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/**
 * The bundled source shims (`assets/media/`, copies of `contracts/source-shims/`), each checked against its pin
 * before it is evaluated, as [MediaPrelude] is. `scripts/sync-media-prelude.sh` copies the files; a unit test
 * compares [PINS] with the shared `shims.sha256`.
 */
object MediaShims {
    const val SORA_SHA256 = "550ae93f6afe2fbaf2d140a6d1210cb2bc15069c0a88b62e3c7fb514af8748b2"
    const val HAYASE_SHA256 = "b3a4376b9231312728f6ed27ef98fba01465c330549245eaf7164eb66cddc3f8"
    const val SORA_ASSET = "media/sora-shim.js"
    const val HAYASE_ASSET = "media/hayase-shim.js"

    /** Shared path in `shims.sha256` to the pin; the asset is `media/<file name>`. */
    val PINS: Map<String, String> = mapOf(
        "sora/sora-shim.js" to SORA_SHA256,
        "hayase/hayase-shim.js" to HAYASE_SHA256,
        "common/shim-base.js" to "ae76f370e6a2e4bb8faa873e48ab003502cd75709031de70f4cf4ad29e409133",
        "common/manga-base.js" to "b7e5d347b700ed918d4131296e9a9283f031a8c55654c625b6b2e6fb2307e988",
        "paperback/paperback-shim.js" to "5619562b7354a0e7c1fca8c33d41c517552550c8004beea885f54217c14a7f0d",
        "mana/mana-shim.js" to "78b68f356fc4f47c61fa5daee78b5bf7e2b4d7726dc2c55130c9a523b322b3ae",
        "suwatte/suwatte-shim.js" to "4a5ca9826bacac403a1d7ab5e0a11f06dc449bf7237d2db76b03ac2a7a0043e0",
        "seanime/seanime-shim.js" to "00232887abe142d2bd98cf8c4d241e7d813573f8fc74490a14598541b345bd0f",
        "seanime/ts-strip.js" to "6e83aa2cc879f57e75a29ddc7266a53e7e7c95b4867840d7c5c92b19750783e5",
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

    /**
     * Whether a Seanime load entry (`{manifest, …}` as JSON text) is a TypeScript extension: its context then also
     * loads `ts-strip.js` (the bundled TypeScript transform the shim converts the payload with).
     */
    fun seanimeIsTypeScript(entryJson: String): Boolean = runCatching {
        val manifest = (Json.parseToJsonElement(entryJson) as? JsonObject)?.get("manifest") as? JsonObject
        (manifest?.get("language") as? JsonPrimitive)?.content.equals("typescript", ignoreCase = true)
    }.getOrDefault(false)

    /** `ts-strip.js` as a script pair when [entryJson] is a Seanime TypeScript extension, else nothing. */
    fun tsStripFor(context: Context, entryJson: String): List<Pair<String, String>> =
        if (seanimeIsTypeScript(
                entryJson,
            )
        ) {
            listOf("ts-strip.js" to fromAssets(context, "seanime/ts-strip.js"))
        } else {
            emptyList()
        }

    private fun read(context: Context, asset: String) =
        context.assets.open(asset).use { it.readBytes().toString(Charsets.UTF_8) }

    private fun verified(name: String, text: String, pin: String): String {
        val actual = MediaPrelude.sha256(text.toByteArray())
        if (actual != pin) throw MediaLoadException("The bundled $name does not match its pin ($actual)")
        return text
    }
}
