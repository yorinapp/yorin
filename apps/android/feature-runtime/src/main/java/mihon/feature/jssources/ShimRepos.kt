package mihon.feature.jssources

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import java.security.MessageDigest

/** The manga formats run by a shim in the manga JS context (`contracts/source-shims/README.md`, "Manga context"). */
enum class ShimFormat(
    val id: String,
    val loader: String,
    /** The shim's path in `contracts/source-shims` (and in `shims.sha256`). */
    val shimPath: String,
    val label: String,
) {
    PAPERBACK("paperback", "__paperbackShim", "paperback/paperback-shim.js", "Paperback"),
    MANA("mana", "__manaShim", "mana/mana-shim.js", "Mana"),
    SUWATTE("suwatte", "__suwatteShim", "suwatte/suwatte-shim.js", "Suwatte"),
    SEANIME("seanime", "__seanimeShim", "seanime/seanime-shim.js", "Seanime"),

    /** Kept here for the repository list and backups only: IReader runs in the novel context, not this one. */
    IREADER("ireader", "__ireaderShim", "ireader/ireader-shim.js", "IReader"),
    ;

    /** `shim.<format>.<hash of the repository address>.<id>`, the package of the installed source. */
    fun pkg(repoUrl: String, sourceId: String): String =
        "$id.${jsSha256Hex(repoUrl).take(8)}.${sourceId.filter { it.isLetterOrDigit() || it in "._-" }}"

    companion object {
        fun of(id: String?) = entries.firstOrNull { it.id == id }

        /** The format a `pkg` of an installed shim source belongs to, or null for an ordinary JS extension. */
        fun ofPkg(pkg: String) = entries.firstOrNull { pkg.startsWith(it.id + ".") }
    }
}

/** One source a repository lists. [raw] is the entry JSON `<loader>.load` takes; [codeUrl] is where its code is. */
class ShimRepoEntry(
    val format: ShimFormat,
    val repoUrl: String,
    val id: String,
    val name: String,
    val version: String,
    val lang: String,
    val nsfw: Boolean,
    val iconUrl: String?,
    val websiteUrl: String?,
    val raw: JsonObject,
    val codeUrl: String?,
    /** In words when this entry cannot run here (a tracker); it is listed but never installed. */
    val unsupported: String? = null,
    /** The code when the repository carries it inline (a Seanime manifest's payload) and no [codeUrl] holds it. */
    val inlineCode: ByteArray? = null,
) {
    val pkg: String get() = format.pkg(repoUrl, id)
}

class ShimRepo(val format: ShimFormat, val url: String, val name: String, val entries: List<ShimRepoEntry>)

class ShimRepoFormatException(message: String) : Exception(message)

/** Reads the repository files of Paperback, Mana and Suwatte (plain JSON); a Seanime extension is read by its shim. */
object ShimRepoReader {

    fun read(format: ShimFormat, repoUrl: String, text: String): ShimRepo {
        val root = try {
            jsJson.parseToJsonElement(text) as? JsonObject
        } catch (_: Exception) {
            null
        } ?: throw ShimRepoFormatException("Not a ${format.label} repository: the file is not a JSON object")
        return when (format) {
            ShimFormat.PAPERBACK -> paperback(repoUrl, root)
            ShimFormat.MANA -> mana(repoUrl, root)
            ShimFormat.SUWATTE -> suwatte(repoUrl, root)
            ShimFormat.SEANIME -> throw ShimRepoFormatException("A Seanime extension is read by its manifest")
            ShimFormat.IREADER -> throw ShimRepoFormatException("An IReader repository is read by its index")
        }
    }

    /** The folder a repository file sits in, without a trailing slash; a bare folder address is its own. */
    fun folder(repoUrl: String): String {
        val clean = repoUrl.substringBefore('#').substringBefore('?')
        val last = clean.substringAfterLast('/')
        return (if ('.' in last && last.endsWith(".json")) clean.substringBeforeLast('/') else clean).trimEnd('/')
    }

    private fun paperback(repoUrl: String, root: JsonObject): ShimRepo {
        val builtWith = root["builtWith"] ?: throw ShimRepoFormatException("Not a Paperback repository: no builtWith")
        val sources = root["sources"] as? JsonArray
            ?: throw ShimRepoFormatException("Not a Paperback repository: no sources")
        val base = folder(repoUrl)
        // The 0.8 toolchain writes `<id>/source.js`; 0.9 (1.0.0-alpha) writes `<id>/index.js`.
        val toolchain = builtWith as? JsonObject
        val version = (toolchain?.string("types") ?: toolchain?.string("toolchain")).orEmpty()
        val oldBundle = version.startsWith("0.") && !version.startsWith("0.9")
        val entries = sources.filterIsInstance<JsonObject>().mapNotNull { s ->
            val id = s.string("id") ?: return@mapNotNull null
            // 0.8 intents: 1 is chapters, 2 is tracking. A tracker without chapters has nothing to read.
            val intents = (s["intents"] as? JsonPrimitive)?.contentOrNull?.toIntOrNull() ?: 0
            ShimRepoEntry(
                format = ShimFormat.PAPERBACK,
                repoUrl = repoUrl,
                id = id,
                name = s.string("name") ?: id,
                version = s.string("version") ?: "0",
                lang = lang(s.string("language")),
                nsfw = s.string("contentRating").equals("ADULT", ignoreCase = true),
                iconUrl = s.string("icon")?.let { "$base/$id/includes/$it" },
                websiteUrl = s.string("websiteBaseURL"),
                raw = JsonObject(
                    mapOf("source" to s, "builtWith" to builtWith, "repoUrl" to JsonPrimitive(base)),
                ),
                codeUrl = "$base/$id/${if (oldBundle) "source.js" else "index.js"}",
                unsupported = "Paperback trackers are not supported in Yorin".takeIf {
                    oldBundle && intents and 3 == 2
                },
            )
        }
        return ShimRepo(
            ShimFormat.PAPERBACK,
            repoUrl,
            (root["repository"] as? JsonObject)?.string("name") ?: base,
            entries,
        )
    }

    private fun mana(repoUrl: String, root: JsonObject): ShimRepo {
        val sources =
            root["sources"] as? JsonArray ?: throw ShimRepoFormatException("Not a Mana repository: no sources")
        val base = folder(repoUrl)
        val entries = sources.filterIsInstance<JsonObject>().mapNotNull { s ->
            val id = s.string("id") ?: return@mapNotNull null
            val path = s.string("path") ?: return@mapNotNull null
            ShimRepoEntry(
                format = ShimFormat.MANA,
                repoUrl = repoUrl,
                id = id,
                name = s.string("name") ?: id,
                version = s.string("version") ?: "0",
                lang = lang(
                    (s["supportedLanguages"] as? JsonArray)?.firstOrNull()?.let {
                        (it as? JsonPrimitive)?.contentOrNull
                    },
                ),
                nsfw = adult(s["rating"]),
                iconUrl = null,
                websiteUrl = s.string("website"),
                raw = JsonObject(mapOf("source" to s, "repoUrl" to JsonPrimitive(repoUrl))),
                codeUrl = "$base/sources/${encode(path)}.mana",
                unsupported = "Mana trackers are not supported in Yorin yet".takeIf {
                    s.string("environment").let { env -> env != null && env != "source" }
                },
            )
        }
        return ShimRepo(ShimFormat.MANA, repoUrl, root.string("repositoryName") ?: base, entries)
    }

    private fun suwatte(repoUrl: String, root: JsonObject): ShimRepo {
        // A v1 list has `runners` (code in runners/); the newer catalog has `sources` (code in sources/).
        val codeFolder = if (root["runners"] is JsonArray) "runners" else "sources"
        val runners = root[codeFolder] as? JsonArray ?: throw ShimRepoFormatException("Not a Suwatte list: no runners")
        val base = folder(repoUrl)
        val entries = runners.filterIsInstance<JsonObject>().mapNotNull { r ->
            val id = r.string("id") ?: return@mapNotNull null
            val path = r.string("path") ?: return@mapNotNull null
            ShimRepoEntry(
                format = ShimFormat.SUWATTE,
                repoUrl = repoUrl,
                id = id,
                name = r.string("name") ?: id,
                version = r.string("version") ?: "0",
                lang = lang(
                    ((r["supportedLanguages"] ?: r["languages"]) as? JsonArray)?.firstOrNull()?.let {
                        (it as? JsonPrimitive)?.contentOrNull
                    },
                ),
                nsfw = adult(r["rating"]),
                iconUrl = null,
                websiteUrl = r.string("website"),
                raw = JsonObject(mapOf("runner" to r, "listUrl" to JsonPrimitive(repoUrl))),
                codeUrl = "$base/$codeFolder/${encode(path)}.stt",
                unsupported = if (r.string("environment").let { env ->
                        env != null && env != "source" && env != "jsc"
                    }
                ) {
                    "Suwatte trackers are not supported in Yorin yet"
                } else if ((r["capabilities"] as? JsonArray)?.any {
                        (it as? JsonPrimitive)?.contentOrNull == "novels"
                    } ==
                    true
                ) {
                    "Suwatte novel sources are not supported in Yorin yet"
                } else {
                    null
                },
            )
        }
        return ShimRepo(ShimFormat.SUWATTE, repoUrl, root.string("listName") ?: base, entries)
    }

    /** `en_US` and `en` are `en`; `multi` and anything unknown are `all`. */
    fun lang(raw: String?): String {
        val code = raw?.substringBefore('_')?.substringBefore('-')?.lowercase().orEmpty()
        return if (code.length in 2..3 && code != "mul") code else "all"
    }

    /** 0 safe, 1 mixed (most scanlation sites), 2 NSFW, as the shims read it. */
    private fun adult(rating: JsonElement?): Boolean {
        val value = (rating as? JsonPrimitive)?.contentOrNull ?: return false
        return value.equals("NSFW", ignoreCase = true) || (value.toIntOrNull() ?: 0) >= 2
    }

    private fun encode(path: String): String = path.split('/').joinToString("/") {
        java.net.URLEncoder.encode(it, "UTF-8").replace("+", "%20")
    }

    private fun JsonObject.string(key: String): String? =
        (this[key] as? JsonPrimitive)?.takeIf {
            it.isString || key == "version"
        }?.contentOrNull?.takeIf { it.isNotBlank() }
}

internal fun jsSha256Hex(text: String): String =
    MessageDigest.getInstance("SHA-256").digest(text.toByteArray()).joinToString("") { "%02x".format(it) }
