package app.yorin.yorin_extensions.host

import eu.kanade.tachiyomi.extension.model.Extension
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import mihon.data.extension.host.ExtensionFamily
import mihon.domain.extension.model.ExtensionStore

/** `repo`'s answer, `{store, extensions}`, in the form of Yorin Server's host and the iOS runtime. */
object RepoJson {

    fun repository(store: ExtensionStore, extensions: List<Extension.Available>): JsonObject = buildJsonObject {
        put("store", store(store))
        put("extensions", JsonArray(extensions.map(::available)))
    }

    fun store(store: ExtensionStore): JsonObject = buildJsonObject {
        put("indexUrl", store.indexUrl)
        put("name", store.name)
        put("badgeLabel", store.badgeLabel)
        put("signingKey", store.signingKey)
        put("website", store.contact.website)
        put("discord", store.contact.discord)
        put("isLegacy", store.isLegacy)
        put("extensionListUrl", store.extensionListUrl)
    }

    fun available(e: Extension.Available): JsonObject = buildJsonObject {
        put("name", e.name)
        put("pkg", e.pkgName)
        put("family", ExtensionFamily.of(e.pkgName, e.libVersion).code)
        put("apkUrl", e.apkUrl)
        put("iconUrl", e.iconUrl)
        put("libVersion", e.libVersion)
        put("versionCode", e.versionCode)
        put("versionName", e.versionName)
        put("lang", e.lang)
        put("contentWarning", e.contentWarning.name)
        put(
            "sources",
            JsonArray(
                e.sources.map { s ->
                    buildJsonObject {
                        put("id", s.id.toString())
                        put("name", s.name)
                        put("lang", s.lang)
                        put("baseUrl", s.baseUrl)
                    }
                },
            ),
        )
    }
}
