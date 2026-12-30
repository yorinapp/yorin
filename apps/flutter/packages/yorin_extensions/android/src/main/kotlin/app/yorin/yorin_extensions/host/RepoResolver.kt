package app.yorin.yorin_extensions.host

import eu.kanade.tachiyomi.extension.model.Extension
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.protobuf.ProtoBuf
import mihon.data.extension.host.ExtensionIndex
import mihon.data.extension.host.RepoRedirects
import mihon.domain.extension.model.ContentWarning
import mihon.domain.extension.model.ExtensionStore

/**
 * Reads a repository as Mihon's [ExtensionIndex] does, and falls back to the JSON list beside it when that fails.
 *
 * Aniyomi repositories share Mihon's `repo.json` and `index.min.json`, but their `index_v2` (`index.pb`) is another
 * protobuf (a torrent flag moves the sources field), and some leave out fields Mihon's models require. Native reads
 * them with its own Aniyomi reader, which drops to the JSON list when the `index_v2` can't be read; this does the
 * same, leniently.
 */
object RepoResolver {

    suspend fun resolve(
        json: Json,
        protoBuf: ProtoBuf,
        url: String,
        get: suspend (String) -> RepoRedirects.Answer,
    ): Pair<ExtensionStore, List<Extension.Available>> {
        try {
            return ExtensionIndex.resolve(json, protoBuf, url, get)
        } catch (e: IllegalArgumentException) {
            val base = baseOf(url) ?: throw e
            // A folder (or an index.min.json that isn't there) of a repository that publishes only Mihon's protobuf
            // store index: `index.pb` beside it.
            if (!url.substringBefore('?').endsWith("/index.pb")) {
                try {
                    return ExtensionIndex.resolve(json, protoBuf, "$base/index.pb", get)
                } catch (_: IllegalArgumentException) {
                    // Not there either: the JSON list below.
                }
            }
            return try {
                legacy(json, base, get)
            } catch (inner: IllegalArgumentException) {
                // The first reason is the one for the address the user gave, unless the fallback found a repository.
                throw IllegalArgumentException(inner.message ?: e.message, e)
            }
        }
    }

    /** The folder holding `repo.json` and `index.min.json`: [url] without one of their names, query or slashes. */
    fun baseOf(url: String): String? {
        var base = url.trim().substringBefore('#').substringBefore('?').trimEnd('/')
        for (name in listOf("/index.min.json", "/repo.json", "/index.pb", "/index.json")) {
            if (base.endsWith(name)) {
                base = base.removeSuffix(name)
                break
            }
        }
        return base.takeIf { it.startsWith("http://") || it.startsWith("https://") }
    }

    private suspend fun legacy(
        json: Json,
        base: String,
        get: suspend (String) -> RepoRedirects.Answer,
    ): Pair<ExtensionStore, List<Extension.Available>> {
        val repoUrl = "$base/repo.json"
        val repo = parse(json, RepoRedirects.fetch(repoUrl, get)) as? JsonObject
            ?: throw IllegalArgumentException("Not an extension repository: $repoUrl")
        val meta = repo["meta"] as? JsonObject
            ?: throw IllegalArgumentException("Not an extension repository: $repoUrl has no meta")
        val key = meta.text("signingKeyFingerprint")
            ?: throw IllegalArgumentException("$repoUrl has no signingKeyFingerprint")
        val name = meta.text("name") ?: base.substringAfterLast('/')
        val store = ExtensionStore(
            indexUrl = repoUrl,
            name = name,
            badgeLabel = meta.text("shortName") ?: name,
            signingKey = key,
            contact = ExtensionStore.Contact(website = meta.text("website").orEmpty(), discord = null),
            isLegacy = true,
            extensionListUrl = null,
        )
        val list = parse(json, RepoRedirects.fetch("$base/index.min.json", get)) as? JsonArray
            ?: throw IllegalArgumentException("Not an extension list: $base/index.min.json")
        return store to list.mapNotNull { (it as? JsonObject)?.let { entry -> extension(entry, store, base) } }
    }

    private fun extension(e: JsonObject, store: ExtensionStore, base: String): Extension.Available? {
        val pkg = e.text("pkg") ?: return null
        val apk = e.text("apk") ?: return null
        val lang = e.text("lang") ?: "all"
        val version = e.text("version") ?: return null
        val sources = (e["sources"] as? JsonArray).orEmpty().mapNotNull { s ->
            val o = s as? JsonObject ?: return@mapNotNull null
            Extension.Available.Source(
                id = (o["id"] as? JsonPrimitive)?.let { it.longOrNull ?: it.contentOrNull?.toLongOrNull() } ?: return@mapNotNull null,
                lang = o.text("lang") ?: lang,
                name = o.text("name") ?: return@mapNotNull null,
                baseUrl = o.text("baseUrl").orEmpty(),
            )
        }
        val label = e.text("name") ?: pkg
        return Extension.Available(
            name = label.substringAfter("Tachiyomi: ").substringAfter("Aniyomi: "),
            pkgName = pkg,
            apkUrl = "$base/apk/$apk",
            iconUrl = "$base/icon/$pkg.png",
            libVersion = version.substringBeforeLast('.').toDoubleOrNull() ?: 0.0,
            versionCode = (e["code"] as? JsonPrimitive)?.let { it.longOrNull ?: it.contentOrNull?.toLongOrNull() } ?: 0L,
            versionName = version,
            lang = lang,
            contentWarning = if ((e["nsfw"] as? JsonPrimitive)?.let { it.intOrNull ?: it.contentOrNull?.toIntOrNull() } == 1) {
                ContentWarning.NSFW
            } else {
                ContentWarning.SAFE
            },
            sources = sources.ifEmpty { listOf(Extension.Available.Source(0, label, lang, "")) },
            store = store,
        )
    }

    private fun JsonObject.text(key: String): String? = (this[key] as? JsonPrimitive)?.contentOrNull?.takeIf { it.isNotBlank() }

    private fun parse(json: Json, bytes: ByteArray) = try {
        json.parseToJsonElement(ExtensionIndex.gunzip(bytes).decodeToString().trimStart('﻿').trimStart())
    } catch (e: kotlinx.serialization.SerializationException) {
        throw IllegalArgumentException("Not a JSON extension index", e)
    }
}
