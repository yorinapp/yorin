// Ported from apps/android/app/src/main/java/eu/kanade/domain/extension/interactor/TrustExtension.kt (Mihon,
// Apache-2.0): an extension is trusted when an added repository's signing key signed it, or when the user trusted
// that exact `pkg:versionCode:signature`.
package app.yorin.yorin_extensions.host

import android.content.Context
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonObject
import mihon.data.extension.host.ExtensionSupport

/** Where [ExtensionTrust] keeps its state between launches; a map in tests. */
interface TrustStore {
    fun read(): String?
    fun write(value: String)
}

class PreferencesTrustStore(context: Context) : TrustStore {
    private val prefs = context.getSharedPreferences("yorin_extensions", Context.MODE_PRIVATE)
    override fun read(): String? = prefs.getString(KEY, null)
    override fun write(value: String) {
        prefs.edit().putString(KEY, value).apply()
    }

    private companion object {
        const val KEY = "trust"
    }
}

/**
 * Native keeps the repositories (with their signing keys) in its database and the trusted extensions in
 * `SourcePreferences.trustedExtensions`. Here the app sends its repository list ([configure]); the keys come with it
 * or are learnt when the host reads a repository ([learn]). Kept by the host so shared extensions are judged at
 * launch, before the app has read any repository.
 *
 * Extensions installed privately by an earlier version were checked only when installed. Until every configured
 * repository's key is known ([strict]), private ones stay trusted, so nothing that worked disappears offline; shared
 * ones are always checked.
 */
class ExtensionTrust(private val store: TrustStore) {
    private var repositories: List<String> = emptyList()
    private val keys = LinkedHashMap<String, String>()
    private val trusted = LinkedHashSet<String>()

    /** True once every configured repository's key is known; then private extensions are checked like native. */
    var strict = false
        private set

    init {
        store.read()?.let { text ->
            runCatching {
                val obj = Json.parseToJsonElement(text).jsonObject
                repositories = obj.strings("repositories")
                (obj["keys"] as? JsonObject)?.forEach { (url, key) -> (key as? JsonPrimitive)?.content?.let { keys[url] = it } }
                trusted += obj.strings("trusted")
                strict = (obj["strict"] as? JsonPrimitive)?.content == "true"
            }
        }
    }

    /** The signing keys of the configured repositories that are known. */
    @Synchronized
    fun signingKeys(): Set<String> = repositories.mapNotNullTo(LinkedHashSet()) { keys[it] }

    @Synchronized
    fun trustedExtensions(): Set<String> = trusted.toSet()

    /** Native `TrustExtension.isTrusted`; a private extension also passes while not [strict]. */
    @Synchronized
    fun isTrusted(pkgName: String, versionCode: Long, signatures: List<String>, isShared: Boolean): Boolean {
        if (!isShared && !strict) return true
        if (signatures.isEmpty()) return false
        return ExtensionSupport.isTrusted(pkgName, versionCode, signatures, signingKeys(), trusted)
    }

    /**
     * The app's repositories (`[{url, signingKey?}]`). Answers whether what counts as trusted changed. Keys of
     * repositories no longer listed are forgotten, as native drops a removed store.
     */
    @Synchronized
    fun configure(list: List<Pair<String, String?>>): Boolean {
        val before = signingKeys() to strict
        repositories = list.map { it.first }.distinct()
        for ((url, key) in list) if (!key.isNullOrBlank()) keys[url] = key
        keys.keys.retainAll(repositories.toSet())
        // With no repository there is nothing to check private extensions against (a fresh install, or extensions
        // carried over from the native app before its repositories are added): they keep working.
        if (repositories.isNotEmpty() && repositories.all { it in keys }) strict = true
        save()
        return (signingKeys() to strict) != before
    }

    /** A repository read by the host answered [key]. Answers whether the trusted keys changed. */
    @Synchronized
    fun learn(url: String, key: String?): Boolean {
        if (key.isNullOrBlank() || keys[url] == key) return false
        val before = signingKeys() to strict
        keys[url] = key
        if (repositories.isNotEmpty() && repositories.all { it in keys }) strict = true
        save()
        return (signingKeys() to strict) != before
    }

    /** Native `TrustExtension.trust`: replaces any earlier trusted version of [pkgName]. */
    @Synchronized
    fun trust(pkgName: String, versionCode: Long, signatureHash: String) {
        trusted.removeAll { it.startsWith("$pkgName:") }
        trusted += "$pkgName:$versionCode:$signatureHash"
        save()
    }

    /** Native `TrustExtension.revokeAll`. */
    @Synchronized
    fun revokeAll() {
        trusted.clear()
        save()
    }

    private fun save() {
        store.write(
            JsonObject(
                mapOf(
                    "repositories" to kotlinx.serialization.json.JsonArray(repositories.map(::JsonPrimitive)),
                    "keys" to JsonObject(keys.mapValues { JsonPrimitive(it.value) }),
                    "trusted" to kotlinx.serialization.json.JsonArray(trusted.map(::JsonPrimitive)),
                    "strict" to JsonPrimitive(strict),
                ),
            ).toString(),
        )
    }
}
