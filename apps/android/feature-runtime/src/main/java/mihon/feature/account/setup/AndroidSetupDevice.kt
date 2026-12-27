package mihon.feature.account.setup

import android.content.Context
import androidx.core.content.edit
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesTo
import eu.kanade.domain.base.BasePreferences
import eu.kanade.domain.source.service.SourcePreferences
import eu.kanade.tachiyomi.extension.ExtensionManager
import eu.kanade.tachiyomi.extension.model.InstallStep
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.dropWhile
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.add
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import mihon.core.metro.metroGraph
import mihon.domain.extension.repository.ExtensionStoreRepository
import mihon.feature.jssources.JsExtensionManager
import mihon.feature.media.aniyomi.AniyomiExtensionManager
import mihon.feature.media.jellyfin.JellyfinServers
import mihon.feature.media.nuvio.NuvioPlugins
import mihon.feature.media.runtime.MediaRepoFormat
import mihon.feature.media.runtime.MediaSourceManager
import mihon.feature.media.stremio.AddonPreview
import mihon.feature.media.stremio.StremioAddonManager
import mihon.feature.media.stremio.StremioManifest
import mihon.feature.novels.opds.OpdsServers
import mihon.feature.novels.runtime.NovelSourceManager
import mihon.feature.sources.LanguageGroups
import mihon.feature.sources.SourceChoices
import mihon.feature.suwayomi.SuwayomiServers
import shiori.domain.novel.repository.NovelSourceRepoRepository
import yorin.account.PlanPlatform
import yorin.account.PlanRow
import yorin.account.SetupDevice
import yorin.account.SetupItem
import yorin.account.SetupKeys
import yorin.account.SetupLocal
import java.io.File
import java.util.Locale

/** What setup sync needs from the app graph. */
@ContributesTo(AppScope::class)
interface SetupGraph {
    val setupSourcePreferences: SourcePreferences
    val setupBasePreferences: BasePreferences
    val setupExtensions: ExtensionManager
    val setupExtensionStores: ExtensionStoreRepository
    val setupJs: JsExtensionManager
    val setupMedia: MediaSourceManager
    val setupAniyomi: AniyomiExtensionManager
    val setupNovels: NovelSourceManager
    val setupNovelRepos: NovelSourceRepoRepository
    val setupAddons: StremioAddonManager
    val setupNuvio: NuvioPlugins
    val setupOpds: OpdsServers
    val setupJellyfin: JellyfinServers
    val setupSuwayomi: SuwayomiServers
}

/** This device's repos, extensions, add-ons, servers and source choices, as setup rows. */
class AndroidSetupDevice(private val context: Context) : SetupDevice {
    private val g by lazy { context.metroGraph<SetupGraph>() }

    override val platform: PlanPlatform
        get() = PlanPlatform("android", g.setupBasePreferences.extensionInstaller.get().name.lowercase())

    // Collect

    override suspend fun collect(): List<SetupLocal> {
        val out = mutableListOf<SetupLocal>()
        fun add(item: SetupItem, data: JsonObject) {
            SetupKeys.key(item)?.let { out += SetupLocal(it, item.kind, data) }
        }
        fun repo(format: String, url: String, name: String, kind: String, signing: String? = null) =
            add(
                SetupItem.Repo(format, url),
                buildJsonObject {
                    put("url", url)
                    put("name", name)
                    put("kind", kind)
                    signing?.let { put("signing_key", it) }
                },
            )

        g.setupExtensionStores.getAll().forEach { repo("mihon-apk", it.indexUrl, it.name, "manga", it.signingKey) }
        g.setupJs.repositories.value.forEach { repo("yorin-js", it, hostOf(it), "manga") }
        val media = g.setupMedia
        media.start()
        media.repositories.value.forEach {
            val format = if (it.kind == MediaRepoFormat.ANIYOMI.kind) "aniyomi-apk" else it.kind
            repo(format, it.url, it.name, "media", it.signingKey)
        }
        g.setupNovelRepos.getAll().forEach { repo("lnreader", it.url, it.name, "novel") }
        val nuvio = g.setupNuvio
        nuvio.start()
        val nuvioRepos = nuvio.repos.value.orEmpty()
        nuvioRepos.forEach { repo("nuvio", it.url, it.manifest.name, "media") }

        val extensions = g.setupExtensions
        (extensions.getLoadedExtensions() + extensions.getNotLoadedExtensions()).forEach { e ->
            val store = e.store?.indexUrl ?: return@forEach
            add(SetupItem.Ext("mihon-apk", e.pkgName), ext(store, e.name, e.lang.orEmpty(), e.versionName))
        }
        g.setupJs.installed.value.orEmpty().values.forEach { e ->
            add(
                SetupItem.Ext("yorin-js", e.info.pkg),
                ext(e.repository, e.info.name, e.info.lang, e.info.versionName),
            )
        }
        val aniyomiListings = g.setupAniyomi.available.value
        g.setupAniyomi.installed.value.values.forEach { e ->
            val store = aniyomiListings.entries.firstOrNull { (_, list) -> list.any { it.pkgName == e.pkgName } }?.key
                ?: return@forEach
            add(SetupItem.Ext("aniyomi-apk", e.pkgName), ext(store, e.name, e.lang, e.versionName))
        }
        media.installed.value.orEmpty().values.filter { it.entry.format != MediaRepoFormat.ANIYOMI }.forEach {
            add(
                SetupItem.Media(it.entry.repoUrl, it.entry.key),
                buildJsonObject {
                    put("repo_url", SetupKeys.normalize(it.entry.repoUrl) ?: it.entry.repoUrl)
                    put("key", it.entry.key)
                    put("name", it.entry.name)
                    put("settings", mediaSettings(it.id))
                },
            )
        }
        g.setupNovels.installed().valid.forEach {
            add(
                SetupItem.Plugin("lnreader", it.pluginId),
                buildJsonObject {
                    put("repo_url", SetupKeys.normalize(it.repository) ?: it.repository)
                    put("name", it.name)
                    put("version", it.version)
                },
            )
        }
        nuvioRepos.forEach { r ->
            r.providers.forEach { p ->
                add(
                    SetupItem.Nuvio(r.url, p.entry.id),
                    buildJsonObject {
                        put("repo_url", SetupKeys.normalize(r.url) ?: r.url)
                        put("id", p.entry.id)
                        put("name", p.entry.name)
                        put("version", p.entry.version)
                        put("enabled", p.enabled)
                    },
                )
            }
        }
        val addons = g.setupAddons
        addons.start()
        addons.addons.value.orEmpty().forEach { a ->
            add(
                SetupItem.Addon("stremio", a.key),
                buildJsonObject {
                    put("transport_url", a.key)
                    put("manifest_json", a.manifest.raw.takeIf { it.length < MAX_MANIFEST }.orEmpty())
                    put("position", a.position)
                    put("enabled", a.enabled)
                    put("needs_secret", a.key.startsWith("stremio-secret://"))
                },
            )
        }
        g.setupOpds.servers.value.forEach { server("opds", it.url, it.user, it.name)?.let(out::add) }
        g.setupJellyfin.servers.value.forEach { server("jellyfin", it.url, it.userName, it.name)?.let(out::add) }
        g.setupSuwayomi.servers.value.forEach { server("suwayomi", it.url, it.userName, it.name)?.let(out::add) }

        val prefs = g.setupSourcePreferences
        add(
            SetupItem.Langs,
            buildJsonObject {
                val codes = LanguageGroups.ordered(
                    prefs.enabledLanguages.get(),
                    prefs.languageOrder.get(),
                    Locale.getDefault().language,
                )
                put("codes", buildJsonArray { codes.forEach { add(it) } })
                put("show_every", prefs.showEveryLanguage.get())
            },
        )
        val pinned = prefs.pinnedSources.get()
        val hidden = prefs.disabledSources.get()
        val manga = mangaSourceIds()
        val mediaIds = mediaSourceIds()
        val novel = novelSourceIds()
        val known = manga + mediaIds + novel
        for (id in (pinned + hidden + known).toSortedSet()) {
            val settings = if (id in known) sourcePrefs(id) else JsonObject(emptyMap())
            if (id !in pinned && id !in hidden && settings.isEmpty()) continue
            add(
                SetupItem.Source(id),
                buildJsonObject {
                    put("pinned", id in pinned)
                    put("hidden", id in hidden)
                    put("settings", settings)
                    SourceChoices.kindOf(id, manga, mediaIds, novel)?.let { put("kind", it) }
                },
            )
        }
        return out
    }

    private fun ext(repoUrl: String, name: String, lang: String, version: String) = buildJsonObject {
        put("repo_url", SetupKeys.normalize(repoUrl) ?: repoUrl)
        put("name", name)
        put("lang", lang)
        put("version", version)
    }

    private fun server(format: String, url: String, user: String, name: String): SetupLocal? {
        val item = SetupItem.Server(format, url, user)
        val key = SetupKeys.key(item) ?: return null
        return SetupLocal(
            key,
            "server",
            buildJsonObject {
                put("url", SetupKeys.normalize(url) ?: url)
                put("user", user)
                put("name", name)
            },
        )
    }

    private fun hostOf(url: String) = url.substringAfter("://").substringBefore('/')

    override suspend fun sourceIds(): Set<String> = mangaSourceIds() + mediaSourceIds() + novelSourceIds()

    private suspend fun mangaSourceIds(): Set<String> {
        val ids = mutableSetOf<String>()
        g.setupExtensions.getLoadedExtensions().forEach { e -> e.sources.forEach { ids += it.id.toString() } }
        g.setupJs.installed.value.orEmpty().values.forEach { e -> e.sources.forEach { ids += it.id.toString() } }
        return ids
    }

    private fun mediaSourceIds(): Set<String> =
        g.setupMedia.installed.value.orEmpty().keys.mapTo(HashSet()) { it.toString() }

    private fun novelSourceIds(): Set<String> =
        g.setupNovels.installed().valid.mapTo(HashSet()) { it.sourceId.toString() }

    // Settings

    private fun sourcePrefsFile(id: String) = File(context.applicationInfo.dataDir, "shared_prefs/source_$id.xml")

    private fun sourcePrefs(id: String): JsonObject {
        if (!sourcePrefsFile(id).exists()) return JsonObject(emptyMap())
        val all = context.getSharedPreferences("source_$id", Context.MODE_PRIVATE).all
        return JsonObject(
            all.mapNotNull { (key, value) ->
                if (isSecret(key)) return@mapNotNull null
                val json: JsonElement = when (value) {
                    is Boolean -> JsonPrimitive(value)
                    is Int -> JsonPrimitive(value)
                    is Long -> JsonPrimitive(value)
                    is Float -> JsonPrimitive(value)
                    is String -> JsonPrimitive(value)
                    is Set<*> -> JsonArray(value.filterIsInstance<String>().sorted().map(::JsonPrimitive))
                    else -> return@mapNotNull null
                }
                key to json
            }.toMap(),
        )
    }

    private fun writeSourcePrefs(id: String, settings: JsonObject) {
        if (settings.isEmpty()) return
        val prefs = context.getSharedPreferences("source_$id", Context.MODE_PRIVATE)
        val existing = prefs.all
        prefs.edit {
            settings.forEach { (key, value) ->
                if (isSecret(key)) return@forEach
                when (value) {
                    is JsonArray -> putStringSet(
                        key,
                        value.mapNotNull {
                            (it as? JsonPrimitive)?.contentOrNull
                        }.toSet(),
                    )
                    is JsonPrimitive -> when {
                        value is JsonNull -> remove(key)
                        value.isString -> putString(key, value.content)
                        value.booleanOrNull != null -> putBoolean(key, value.booleanOrNull!!)
                        else -> {
                            val long = value.longOrNull
                            when {
                                existing[key] is Float || long == null -> putFloat(
                                    key,
                                    (value.doubleOrNull ?: 0.0).toFloat(),
                                )
                                existing[key] is Long -> putLong(key, long)
                                long in Int.MIN_VALUE..Int.MAX_VALUE -> putInt(key, long.toInt())
                                else -> putLong(key, long)
                            }
                        }
                    }
                    else -> Unit
                }
            }
        }
    }

    private fun mediaPrefs(id: Long) = context.getSharedPreferences("media_source_$id", Context.MODE_PRIVATE)

    private fun mediaSettings(id: Long): JsonObject = JsonObject(
        mediaPrefs(id).all.mapNotNull { (name, raw) ->
            val key = name.removePrefix(VALUE)
            if (!name.startsWith(VALUE) || raw !is String || isSecret(key)) null else key to JsonPrimitive(raw)
        }.toMap(),
    )

    private fun writeMediaSettings(id: Long, settings: JsonObject) {
        if (settings.isEmpty()) return
        mediaPrefs(id).edit {
            settings.forEach { (key, value) ->
                val text = (value as? JsonPrimitive)?.contentOrNull
                if (text != null && !isSecret(key)) putString(VALUE + key, text)
            }
        }
    }

    private fun isSecret(key: String) = SECRET_WORDS.any { key.contains(it, ignoreCase = true) }

    // Apply

    private var refreshed = 0L

    private suspend fun fresh(block: suspend () -> Unit) {
        if (System.currentTimeMillis() - refreshed < REFRESH_TTL_MS) return
        block()
        refreshed = System.currentTimeMillis()
    }

    override suspend fun install(row: PlanRow): String? {
        val item = SetupKeys.parse(row.key) ?: return "invalid"
        val d = row.data
        return when (item) {
            is SetupItem.Repo -> addRepo(item)
            is SetupItem.Ext -> installExt(item, d)
            is SetupItem.Media -> installMedia(item, d)
            is SetupItem.Plugin -> installPlugin(item, d)
            is SetupItem.Nuvio -> {
                val view = nuvioProviders().firstOrNull { it.repoUrl.norm() == item.repoUrl && it.entry.id == item.id }
                if (view == null) {
                    g.setupNuvio.add(d.str("repo_url") ?: item.repoUrl)
                }
                update(row)
            }
            is SetupItem.Addon -> installAddon(d)
            is SetupItem.Server -> installServer(item, d)
            SetupItem.Langs, is SetupItem.Source -> update(row)
            is SetupItem.Unknown -> "unknown"
        }
    }

    override suspend fun update(row: PlanRow): String? {
        val item = SetupKeys.parse(row.key) ?: return "invalid"
        val d = row.data
        when (item) {
            is SetupItem.Langs -> {
                val prefs = g.setupSourcePreferences
                (d["codes"] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.contentOrNull }?.let {
                    prefs.enabledLanguages.set(it.toSet())
                    prefs.languageOrder.set(it.joinToString(","))
                }
                (d["show_every"] as? JsonPrimitive)?.booleanOrNull?.let(prefs.showEveryLanguage::set)
            }
            is SetupItem.Source -> {
                val prefs = g.setupSourcePreferences
                d["pinned"]?.let { p ->
                    val on = (p as? JsonPrimitive)?.booleanOrNull ?: return@let
                    prefs.pinnedSources.set(
                        if (on) {
                            prefs.pinnedSources.get() + item.sourceId
                        } else {
                            prefs.pinnedSources.get() -
                                item.sourceId
                        },
                    )
                }
                d["hidden"]?.let { h ->
                    val on = (h as? JsonPrimitive)?.booleanOrNull ?: return@let
                    prefs.disabledSources.set(
                        if (on) {
                            prefs.disabledSources.get() + item.sourceId
                        } else {
                            prefs.disabledSources.get() -
                                item.sourceId
                        },
                    )
                }
                (d["settings"] as? JsonObject)?.let { writeSourcePrefs(item.sourceId, it) }
            }
            is SetupItem.Media -> {
                val installed = g.setupMedia.installed.value.orEmpty().values
                    .firstOrNull { it.entry.key == item.id && it.entry.repoUrl.norm() == item.repoUrl }
                (d["settings"] as? JsonObject)?.let { s -> installed?.let { writeMediaSettings(it.id, s) } }
            }
            is SetupItem.Nuvio -> {
                val enabled = (d["enabled"] as? JsonPrimitive)?.booleanOrNull
                val view = nuvioProviders().firstOrNull { it.repoUrl.norm() == item.repoUrl && it.entry.id == item.id }
                if (enabled != null && view != null && view.enabled != enabled) g.setupNuvio.setEnabled(view, enabled)
            }
            is SetupItem.Addon -> {
                val addon = g.setupAddons.addons.value.orEmpty().firstOrNull { it.key.norm() == item.url }
                val enabled = (d["enabled"] as? JsonPrimitive)?.booleanOrNull
                if (addon != null && enabled != null &&
                    addon.enabled != enabled
                ) {
                    g.setupAddons.setEnabled(addon, enabled)
                }
            }
            else -> Unit
        }
        return null
    }

    private fun nuvioProviders() = g.setupNuvio.repos.value.orEmpty().flatMap { it.providers }

    private fun String.norm() = SetupKeys.normalize(this) ?: this

    private suspend fun addRepo(item: SetupItem.Repo): String? {
        when (item.format) {
            "mihon-apk" -> {
                val result = g.setupExtensionStores.insert(item.url)
                if (result.isFailure) return result.exceptionOrNull()?.message ?: "repo"
                g.setupExtensions.findAvailableExtensions()
            }
            "yorin-js" -> g.setupJs.addRepository(item.url)
            "shiori", "zangetsu", "aniyomi-apk" -> g.setupMedia.addRepository(item.url)
            "lnreader" -> g.setupNovels.addRepository(item.url)
            "nuvio" -> g.setupNuvio.add(item.url)
        }
        return null
    }

    private suspend fun installExt(item: SetupItem.Ext, d: JsonObject): String? = when (item.format) {
        "yorin-js" -> {
            fresh { runCatching { g.setupJs.refresh() } }
            val info = g.setupJs.available.value.firstOrNull { it.pkg == item.pkg }
            if (info == null) "Not found in its repository" else g.setupJs.install(info).let { null }
        }
        "mihon-apk" -> {
            fresh { g.setupExtensions.findAvailableExtensions() }
            val wanted = withTimeoutOrNull(AVAILABLE_TIMEOUT_MS) {
                g.setupExtensions.availableExtensionsFlow.first { list -> list.any { it.pkgName == item.pkg } }
            }?.firstOrNull { it.pkgName == item.pkg }
            if (wanted ==
                null
            ) {
                "Not found in its repository"
            } else {
                awaitInstall(g.setupExtensions.installExtension(wanted))
            }
        }
        "aniyomi-apk" -> {
            fresh { g.setupMedia.refresh() }
            val wanted = g.setupAniyomi.available.value.values.flatten().firstOrNull { it.pkgName == item.pkg }
            if (wanted == null) {
                "Not found in its repository"
            } else {
                awaitInstall(
                    g.setupExtensions.installAnimeExtension(
                        wanted.pkgName,
                        wanted.apkUrl,
                        wanted.storeName,
                        setOf(wanted.signingKey),
                    ),
                )
            }
        }
        else -> "platform"
    }

    private suspend fun awaitInstall(flow: Flow<InstallStep>): String? {
        val step = withTimeoutOrNull(INSTALL_TIMEOUT_MS) {
            flow.dropWhile { it == InstallStep.Idle }.first { it.isCompleted() }
        }
        return if (step == InstallStep.Installed) null else "The install didn't finish"
    }

    private suspend fun installMedia(item: SetupItem.Media, d: JsonObject): String? {
        val media = g.setupMedia
        media.start()
        val index = media.addRepository(d.str("repo_url") ?: item.repoUrl)
        val entry = index.entries.firstOrNull { it.key == item.id } ?: return "Not found in its repository"
        (d["settings"] as? JsonObject)?.let { writeMediaSettings(entry.sourceId, it) }
        media.install(entry)
        return null
    }

    private suspend fun installPlugin(item: SetupItem.Plugin, d: JsonObject): String? {
        val (indexes, failures) = g.setupNovels.allIndexes()
        val entry = indexes.flatMap { it.entries }.firstOrNull { it.pluginId == item.id }
            ?: return failures.values.firstOrNull() ?: "Not found in its repository"
        g.setupNovels.install(entry)
        return null
    }

    private suspend fun installAddon(d: JsonObject): String? {
        val url = d.str("transport_url") ?: return "invalid"
        val raw = d.str("manifest_json").orEmpty()
        val manager = g.setupAddons
        val preview = if (raw.isNotEmpty()) AddonPreview(url, StremioManifest.parse(raw)) else manager.preview(url)
        manager.install(preview)
        val installed = manager.addons.value.orEmpty().firstOrNull { it.manifest.id == preview.manifest.id }
        val enabled = (d["enabled"] as? JsonPrimitive)?.booleanOrNull
        if (installed != null && enabled != null && installed.enabled != enabled) manager.setEnabled(installed, enabled)
        return null
    }

    private suspend fun installServer(item: SetupItem.Server, d: JsonObject): String? {
        val url = d.str("url") ?: item.url
        val name = d.str("name").orEmpty()
        when (item.server) {
            "opds" -> g.setupOpds.save(null, name, url, "", "")
            "suwayomi" -> g.setupSuwayomi.add(name, url, "", "")
            else -> return "sign_in"
        }
        return null
    }

    override suspend fun remove(key: String): String? {
        when (val item = SetupKeys.parse(key)) {
            is SetupItem.Repo -> removeRepo(item)
            is SetupItem.Ext -> when (item.format) {
                "yorin-js" -> g.setupJs.uninstall(item.pkg)
                "mihon-apk", "aniyomi-apk" -> g.setupExtensions.uninstallPackage(item.pkg)
            }
            is SetupItem.Media -> g.setupMedia.installed.value.orEmpty().values
                .firstOrNull { it.entry.key == item.id && it.entry.repoUrl.norm() == item.repoUrl }
                ?.let { g.setupMedia.uninstall(it.id) }
            is SetupItem.Plugin -> g.setupNovels.installed().valid.firstOrNull { it.pluginId == item.id }
                ?.let { g.setupNovels.uninstall(it) }
            is SetupItem.Addon -> g.setupAddons.addons.value.orEmpty().firstOrNull { it.key.norm() == item.url }
                ?.let { g.setupAddons.remove(it) }
            is SetupItem.Server -> removeServer(item)
            else -> Unit
        }
        return null
    }

    private suspend fun removeRepo(item: SetupItem.Repo) {
        when (item.format) {
            "mihon-apk" -> g.setupExtensionStores.getAll().firstOrNull { it.indexUrl.norm() == item.url }
                ?.let { g.setupExtensionStores.remove(it.indexUrl) }
            "yorin-js" -> g.setupJs.repositories.value.firstOrNull { it.norm() == item.url }
                ?.let { g.setupJs.removeRepository(it) }
            "shiori", "zangetsu", "aniyomi-apk" -> g.setupMedia.repositories.value.firstOrNull {
                it.url.norm() ==
                    item.url
            }
                ?.let { g.setupMedia.removeRepository(it.url) }
            "lnreader" -> g.setupNovelRepos.getAll().firstOrNull { it.url.norm() == item.url }
                ?.let { g.setupNovels.removeRepository(it.url) }
            "nuvio" -> g.setupNuvio.repos.value.orEmpty().firstOrNull { it.url.norm() == item.url }
                ?.let { g.setupNuvio.remove(it.url) }
        }
    }

    private fun removeServer(item: SetupItem.Server) {
        when (item.server) {
            "opds" -> g.setupOpds.servers.value.firstOrNull { it.url.norm() == item.url && it.user == item.user }
                ?.let { g.setupOpds.remove(it.sourceId) }
            "jellyfin" -> g.setupJellyfin.servers.value.firstOrNull {
                it.url.norm() == item.url &&
                    it.userName == item.user
            }
                ?.let { g.setupJellyfin.remove(it.sourceId) }
            "suwayomi" -> g.setupSuwayomi.servers.value.firstOrNull {
                it.url.norm() == item.url &&
                    it.userName == item.user
            }
                ?.let { g.setupSuwayomi.remove(it.serverId) }
        }
    }

    private fun JsonObject.str(key: String) = (this[key] as? JsonPrimitive)?.contentOrNull?.takeIf { it.isNotEmpty() }

    private companion object {
        const val VALUE = "value."
        const val MAX_MANIFEST = 200_000
        const val REFRESH_TTL_MS = 60_000L
        const val AVAILABLE_TIMEOUT_MS = 20_000L
        const val INSTALL_TIMEOUT_MS = 5 * 60_000L
        val SECRET_WORDS = listOf("password", "passwd", "token", "secret", "apikey", "api_key", "cookie", "session")
    }
}
