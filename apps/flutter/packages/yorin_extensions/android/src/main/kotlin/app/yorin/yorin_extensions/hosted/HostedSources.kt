package app.yorin.yorin_extensions.hosted

import android.content.Context
import android.content.pm.PackageManager
import app.yorin.sourcehosts.HostedMangaSource
import app.yorin.sourcehosts.HostedNovelSource
import app.yorin.sourcehosts.NotLoaded
import app.yorin.sourcehosts.ireader.IReaderEnvironment
import app.yorin.sourcehosts.ireader.IReaderHost
import app.yorin.sourcehosts.kotatsu.KotatsuBridgeFactory
import app.yorin.sourcehosts.kotatsu.KotatsuEnvironment
import app.yorin.sourcehosts.shosetsu.ShosetsuHost
import app.yorin.sourcehosts.shosetsu.ShosetsuRepo
import app.yorin.sourcehosts.shosetsu.ShosetsuRepoParser
import app.yorin.yorin_extensions.host.HostException
import app.yorin.yorin_extensions.host.LoadedExtension
import app.yorin.yorin_extensions.host.NotLoadedExtension
import app.yorin.yorin_extensions.host.string
import app.yorin.yorin_extensions.host.stringOrNull
import eu.kanade.tachiyomi.network.NetworkHelper
import ireader.core.prefs.PreferenceStore
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.put
import okhttp3.Headers
import okhttp3.Request
import java.io.File
import java.io.IOException
import java.security.MessageDigest
import java.util.Locale

/**
 * Kotatsu parser files, Shosetsu Lua extensions and IReader extension APKs on Android (docs/sources-everywhere.md,
 * step 4), through the `:source-hosts` library (apps/android/source-hosts, compiled into this plugin, see build.gradle.kts).
 * They join the extension host as extensions with the pkgName prefix `kotatsu:`, `shosetsu:` or the IReader APK's own
 * package: Kotatsu parsers as manga sources, Shosetsu and IReader sources as Tsundoku-shaped novel sources
 * ([HostedNovelCatalogue]), so the app lists, opens and uninstalls them like Mihon's.
 *
 * Methods ([call], the `hosted.` calls of the host):
 * - `hosted.repo` `{format: "shosetsu" | "ireader", url}`: `{name, entries: [{id, pkg, name, lang, version, iconUrl,
 *   apkUrl?, installed}]}`; Shosetsu's id is its repository id, IReader's is its package.
 * - `hosted.install` `{format: "kotatsu", url | path, name?}`, `{format: "shosetsu", repoUrl, id}` or
 *   `{format: "ireader", apkUrl | path}`: the installed extension, as `install` answers.
 *
 * Everything the user adds is stored read-only under `filesDir/yorin_sources` (Android 14 refuses writable dex files).
 */
class HostedSources(
    private val context: Context,
    private val network: NetworkHelper,
    private val events: (JsonObject) -> Unit = {},
) {
    private val root = File(context.filesDir, "yorin_sources")
    private val json = Json { ignoreUnknownKeys = true }
    private var loaded: List<LoadedExtension>? = null
    private var failed: List<NotLoadedExtension> = emptyList()

    fun installed(): List<LoadedExtension> = synchronized(this) { loaded ?: reload().first }

    fun notLoaded(): List<NotLoadedExtension> = synchronized(this) {
        if (loaded == null) reload()
        failed
    }

    fun owns(pkgName: String): Boolean = installed().any { it.pkgName == pkgName } ||
        notLoaded().any { it.pkgName == pkgName } || pkgName.startsWith("kotatsu:") || pkgName.startsWith("shosetsu:")

    fun uninstall(pkgName: String): JsonElement = synchronized(this) {
        when {
            pkgName.startsWith("kotatsu:") -> File(root, "kotatsu/${pkgName.removePrefix("kotatsu:")}.jar").delete()
            pkgName.startsWith("shosetsu:") -> {
                val id = pkgName.removePrefix("shosetsu:")
                val list = readShosetsu().filterNot { it.id == id }
                File(root, "shosetsu/$id.lua").delete()
                writeShosetsu(list)
                true
            }
            else -> File(root, "ireader/$pkgName.apk").delete()
        }
        loaded = null
        changed("uninstalled", pkgName)
        JsonPrimitive(true)
    }

    /** The installed extensions changed: the app lists them again (the `{type: "extensions"}` event of the host). */
    private fun changed(change: String, pkgName: String) = events(
        buildJsonObject {
            put("type", "extensions")
            put("change", change)
            put("pkgName", pkgName)
        },
    )

    fun call(method: String, args: JsonObject): JsonElement = when (method) {
        "hosted.repo" -> repo(args)
        "hosted.install" -> synchronized(installLock) { install(args) }
        else -> throw HostException("unknownMethod", "unknown method $method")
    }

    private val installLock = Any()

    // ---- loading ----

    private fun reload(): Pair<List<LoadedExtension>, List<NotLoadedExtension>> {
        val extensions = ArrayList<LoadedExtension>()
        val broken = ArrayList<NotLoadedExtension>()
        File(root, "kotatsu").listFiles { f -> f.extension == "jar" }?.sortedBy { it.name }?.forEach { file ->
            val stem = file.nameWithoutExtension
            attempt("kotatsu:$stem", prettify(stem), "kotatsu", extensions, broken) { loadKotatsu(file, stem) }
        }
        readShosetsu().forEach { entry ->
            attempt("shosetsu:${entry.id}", entry.name, "shosetsu", extensions, broken, entry.version) { loadShosetsu(entry) }
        }
        File(root, "ireader").listFiles { f -> f.extension == "apk" }?.sortedBy { it.name }?.forEach { file ->
            attempt(file.nameWithoutExtension, file.nameWithoutExtension, "ireader", extensions, broken) { loadIReader(file) }
        }
        loaded = extensions
        failed = broken
        return extensions to broken
    }

    private fun attempt(
        pkgName: String,
        name: String,
        format: String,
        into: MutableList<LoadedExtension>,
        broken: MutableList<NotLoadedExtension>,
        version: String = "1",
        load: () -> Pair<String, List<eu.kanade.tachiyomi.source.Source>>,
    ) {
        try {
            val (label, sources) = load()
            if (sources.isEmpty()) {
                broken += failure(pkgName, label.ifEmpty { name }, version, "This $format extension has no source Yorin can run")
            } else {
                into += LoadedExtension(
                    pkgName = pkgName,
                    name = label.ifEmpty { name },
                    versionName = version,
                    versionCode = version.filter { it.isDigit() }.toLongOrNull() ?: 1L,
                    libVersion = 1.0,
                    contentWarning = "SAFE",
                    signatures = emptyList(),
                    sources = sources,
                )
            }
        } catch (e: Throwable) {
            broken += failure(pkgName, name, version, reasonOf(e))
        }
    }

    private fun failure(pkgName: String, name: String, version: String, message: String) = NotLoadedExtension(
        pkgName = pkgName,
        name = name,
        versionName = version,
        versionCode = 1,
        family = "manga",
        isShared = false,
        reason = "failed",
        message = message,
        signatures = emptyList(),
    )

    private fun reasonOf(e: Throwable): String = when (e) {
        is HostException, is IllegalStateException -> e.message.orEmpty()
        else -> "${(e.cause ?: e).javaClass.simpleName}: ${(e.cause ?: e).message}"
    }

    private fun headers(): Headers = Headers.Builder().add("User-Agent", network.defaultUserAgentProvider()).build()

    private fun loadKotatsu(file: File, stem: String): Pair<String, List<eu.kanade.tachiyomi.source.Source>> {
        if (!KotatsuDex.hasDex(file)) throw IllegalStateException(KotatsuDex.PLAIN_JAR)
        val dex = KotatsuDex.load(context, file, HostedSources::class.java.classLoader!!)
        val bridge = dex.loader.loadClass("app.yorin.sourcehosts.kotatsu.bridge.YorinKotatsuBridge")
            .getDeclaredConstructor().newInstance() as KotatsuBridgeFactory
        val settings = HostedSettingsStore(context.getSharedPreferences("yorin_hosted_kotatsu_$stem", Context.MODE_PRIVATE)) {
            // A parser read its domain at start-up: load the file again.
            synchronized(this) { loaded = null }
            changed("settings", "kotatsu:$stem")
        }
        val environment = KotatsuEnvironment(
            httpClient = network.client,
            userAgent = network.defaultUserAgentProvider(),
            locales = listOf(Locale.getDefault(), Locale.ENGLISH).distinct(),
            // The parser asks by its name; the screen keeps values by source id (SourceIds' rule).
            setting = { name, key -> settings.value(app.yorin.sourcehosts.SourceIds.of("kotatsu", name), key) },
        )
        val result = bridge.create(environment, dex.classNames)
        val sources = result.sources.map { HostedCatalogue(it as HostedMangaSource, network.client, headers(), settings) }
        return prettify(stem) to sources.also { logSkipped(stem, result.notLoaded) }
    }

    private fun loadShosetsu(entry: InstalledScript): Pair<String, List<eu.kanade.tachiyomi.source.Source>> {
        val script = File(root, "shosetsu/${entry.id}.lua").readText()
        val result = ShosetsuHost.load(
            script,
            network.client,
            { lib -> File(root, "shosetsu/lib/${lib.replace(Regex("[^A-Za-z0-9._-]"), "_")}.lua").takeIf { it.isFile }?.readText() },
            entry.lang,
        )
        val source = result.source ?: throw IllegalStateException(result.notLoaded?.reason ?: "This Shosetsu extension did not load")
        return entry.name to listOf(HostedNovelCatalogue(source as HostedNovelSource, network.client, headers()))
    }

    private fun loadIReader(file: File): Pair<String, List<eu.kanade.tachiyomi.source.Source>> {
        val meta = ireaderMeta(file)
        val loader = IReaderDex.load(context, file, HostedSources::class.java.classLoader!!)
        val environment = IReaderEnvironment(network.client) { sourceClass -> sharedPreferences(sourceClass) }
        val result = IReaderHost.load(loader, meta.sourceClasses, environment)
        val sources = result.sources.map { HostedNovelCatalogue(it, network.client, headers()) }
        logSkipped(meta.pkg, result.notLoaded)
        return meta.label to sources
    }

    private fun sharedPreferences(name: String): PreferenceStore {
        val prefs = context.getSharedPreferences("yorin_ireader_$name", Context.MODE_PRIVATE)
        return object : PreferenceStore {
            override fun getString(key: String, defaultValue: String) = prefs.getString(key, defaultValue) ?: defaultValue
            override fun getInt(key: String, defaultValue: Int) = prefs.getInt(key, defaultValue)
            override fun getBoolean(key: String, defaultValue: Boolean) = prefs.getBoolean(key, defaultValue)
            override fun putString(key: String, value: String) {
                prefs.edit().putString(key, value).apply()
            }
        }
    }

    private fun logSkipped(owner: String, skipped: List<NotLoaded>) {
        for (item in skipped) {
            events(buildJsonObject { put("type", "log"); put("level", "warn"); put("message", "$owner: ${item.name}: ${item.reason}") })
        }
    }

    private class IReaderMeta(val pkg: String, val label: String, val sourceClasses: List<String>)

    /** The APK's package, label, `ireader` feature and `source.class` metadata (`confirm` against a user's extension). */
    private fun ireaderMeta(apk: File): IReaderMeta {
        @Suppress("DEPRECATION")
        val info = context.packageManager.getPackageArchiveInfo(
            apk.absolutePath,
            PackageManager.GET_META_DATA or PackageManager.GET_CONFIGURATIONS,
        ) ?: throw IllegalStateException("This file is not an Android app, so Yorin cannot add it")
        val isIReader = info.reqFeatures.orEmpty().any { it.name?.startsWith("ireader") == true }
        if (!isIReader) throw IllegalStateException("This app is not an IReader extension, so Yorin cannot add it")
        val app = info.applicationInfo
        val declared = app?.metaData?.getString("source.class").orEmpty()
        val classes = declared.split(';', ',').map { it.trim() }.filter { it.isNotEmpty() }
            .map { if (it.startsWith(".")) info.packageName + it else it }
        if (classes.isEmpty()) throw IllegalStateException("This IReader extension names no source, so Yorin cannot add it")
        app?.sourceDir = apk.absolutePath
        app?.publicSourceDir = apk.absolutePath
        val label = (app?.let { context.packageManager.getApplicationLabel(it).toString() } ?: info.packageName)
            .removePrefix("IReader: ")
        return IReaderMeta(info.packageName, label, classes)
    }

    // ---- install ----

    private fun install(args: JsonObject): JsonElement {
        val pkg = when (args.string("format")) {
            "kotatsu" -> installKotatsu(args)
            "shosetsu" -> installShosetsu(args)
            "ireader" -> installIReader(args)
            else -> throw HostException("unsupported", "this host does not run that format")
        }
        val extension = synchronized(this) {
            loaded = null
            installed().firstOrNull { it.pkgName == pkg }
        }
        if (extension == null) {
            val why = notLoaded().firstOrNull { it.pkgName == pkg }?.message ?: "it has no source Yorin can run"
            uninstall(pkg)
            throw HostException("unsupported", why)
        }
        changed("installed", pkg)
        return app.yorin.yorin_extensions.host.HostJson.extension(extension)
    }

    private fun installKotatsu(args: JsonObject): String {
        val tmp = download(args, "kotatsu", ".jar")
        try {
            if (!KotatsuDex.hasDex(tmp)) throw HostException("unsupported", KotatsuDex.PLAIN_JAR)
            val stem = safe(args.stringOrNull("name") ?: nameOf(args, "kotatsu-parsers").removeSuffix(".jar"))
            val target = File(root, "kotatsu/$stem.jar")
            place(tmp, target)
            return "kotatsu:$stem"
        } finally {
            tmp.delete()
        }
    }

    private fun installIReader(args: JsonObject): String {
        val tmp = download(args, "ireader", ".apk")
        try {
            val meta = try {
                ireaderMeta(tmp)
            } catch (e: IllegalStateException) {
                throw HostException("unsupported", e.message.orEmpty())
            }
            place(tmp, File(root, "ireader/${meta.pkg}.apk"))
            return meta.pkg
        } finally {
            tmp.delete()
        }
    }

    private fun installShosetsu(args: JsonObject): String {
        val repoUrl = args.string("repoUrl")
        val id = args.string("id")
        val repo = fetchShosetsu(repoUrl)
        val entry = repo.scripts.firstOrNull { it.id.toString() == id }
            ?: throw HostException("notFound", "the repository has no extension $id")
        val script = fetchText(entry.scriptUrl)
        entry.md5?.let { want ->
            // Some repositories put a SHA-256 in `md5`.
            val algorithm = if (want.length == 64) "SHA-256" else "MD5"
            val got = MessageDigest.getInstance(algorithm).digest(script.toByteArray()).joinToString("") { "%02x".format(it) }
            if (!got.equals(want, ignoreCase = true)) throw HostException("malformed", "the extension does not match the repository's checksum")
        }
        val libs = HashMap<String, String>()
        var pending = requiredLibraries(script)
        while (pending.isNotEmpty()) {
            val next = ArrayList<String>()
            for (name in pending) {
                if (name in libs) continue
                val library = repo.libraries.firstOrNull { it.name == name } ?: continue
                val text = fetchText(library.url)
                libs[name] = text
                next += requiredLibraries(text)
            }
            pending = next
        }
        synchronized(this) {
            val dir = File(root, "shosetsu").apply { mkdirs() }
            File(dir, "lib").apply { mkdirs() }
            for ((name, text) in libs) writeReplacing(File(dir, "lib/${safe(name)}.lua"), text.toByteArray())
            writeReplacing(File(dir, "${entry.id}.lua"), script.toByteArray())
            val keep = readShosetsu().filterNot { it.id == id }
            writeShosetsu(keep + InstalledScript(id, entry.name, entry.lang, entry.version, repoUrl, entry.imageUrl))
        }
        return "shosetsu:$id"
    }

    private fun requiredLibraries(script: String): List<String> =
        Regex("""[Rr]equire\s*\(?\s*["']([^"']+)["']""").findAll(script).map { it.groupValues[1] }.distinct().toList()

    private fun repo(args: JsonObject): JsonElement = when (val format = args.string("format")) {
        "shosetsu" -> {
            val url = args.string("url")
            val repo = fetchShosetsu(url)
            val installed = synchronized(this) { readShosetsu() }.associateBy { it.id }
            buildJsonObject {
                put("name", url.substringBeforeLast('/').substringAfterLast('/'))
                put("entries", buildJsonArray {
                    for (e in repo.scripts) add(buildJsonObject {
                        put("id", e.id.toString())
                        put("pkg", "shosetsu:${e.id}")
                        put("name", e.name)
                        put("lang", e.lang)
                        put("version", e.version)
                        put("iconUrl", e.imageUrl)
                        put("installed", installed.containsKey(e.id.toString()))
                        put("installedVersion", installed[e.id.toString()]?.version)
                    })
                })
            }
        }
        "ireader" -> {
            val url = args.string("url")
            val body = json.parseToJsonElement(fetchText(url))
            val base = url.substringBefore('#').substringBefore('?').substringBeforeLast('/')
            val installedPkgs = installed().map { it.pkgName }.toSet()
            buildJsonObject {
                put("name", base.substringAfterLast('/'))
                put("entries", buildJsonArray {
                    for (element in (body as? JsonArray).orEmpty()) {
                        val o = element as? JsonObject ?: continue
                        val pkg = o["pkg"]?.text() ?: continue
                        val apk = o["apk"]?.text() ?: continue
                        val label = o["name"]?.text() ?: pkg
                        add(buildJsonObject {
                            put("id", pkg)
                            put("pkg", pkg)
                            put("name", label.removePrefix("IReader: "))
                            put("lang", o["lang"]?.text() ?: "all")
                            put("version", o["version"]?.text() ?: o["ver"]?.text() ?: "")
                            put("apkUrl", if (apk.startsWith("http")) apk else "$base/apk/$apk")
                            put("iconUrl", "$base/icon/$pkg.png")
                            put("installed", pkg in installedPkgs)
                        })
                    }
                })
            }
        }
        else -> throw HostException("unsupported", "this host does not run $format repositories")
    }

    private fun JsonElement.text(): String? = (this as? JsonPrimitive)?.contentOrNull?.takeIf { it.isNotBlank() }

    private fun fetchShosetsu(url: String): ShosetsuRepo {
        val index = if (url.substringBefore('?').endsWith(".json")) url else url.trimEnd('/') + "/index.json"
        return try {
            ShosetsuRepoParser.parse(index, fetchText(index))
        } catch (e: kotlinx.serialization.SerializationException) {
            throw HostException("malformed", "this is not a Shosetsu repository")
        } catch (e: IllegalArgumentException) {
            throw HostException("malformed", "this is not a Shosetsu repository")
        }
    }

    // ---- files and network ----

    private fun fetchText(url: String): String = try {
        network.client.newCall(Request.Builder().url(url).build()).execute().use { response ->
            if (!response.isSuccessful) throw HostException("http", "HTTP ${response.code}")
            response.body.string()
        }
    } catch (e: IOException) {
        throw HostException("network", e.message ?: e.javaClass.simpleName)
    } catch (e: IllegalArgumentException) {
        throw HostException("badRequest", "that is not a web address")
    }

    private fun download(args: JsonObject, folder: String, suffix: String): File {
        val tmp = File.createTempFile("hosted_$folder", suffix, context.cacheDir)
        try {
            val path = args.stringOrNull("path")
            if (path != null) {
                File(path).copyTo(tmp, overwrite = true)
            } else {
                val url = args.stringOrNull("url") ?: args.string("apkUrl")
                try {
                    network.client.newCall(Request.Builder().url(url).build()).execute().use { response ->
                        if (!response.isSuccessful) throw HostException("http", "HTTP ${response.code}")
                        tmp.outputStream().use { out -> response.body.byteStream().copyTo(out) }
                    }
                } catch (e: IOException) {
                    throw HostException("network", e.message ?: e.javaClass.simpleName)
                } catch (e: IllegalArgumentException) {
                    throw HostException("badRequest", "that is not a web address")
                }
            }
            return tmp
        } catch (e: Throwable) {
            tmp.delete()
            throw e
        }
    }

    private fun nameOf(args: JsonObject, fallback: String): String {
        val source = args.stringOrNull("path") ?: args.stringOrNull("url") ?: return fallback
        return source.substringBefore('#').substringBefore('?').substringAfterLast('/').ifEmpty { fallback }
    }

    private fun safe(name: String): String = name.replace(Regex("[^A-Za-z0-9._-]"), "_").ifEmpty { "extension" }

    private fun prettify(stem: String): String = stem.replace('_', ' ').replace('-', ' ').trim()

    /** Moves [from] into [to] as a read-only file, replacing the one there. */
    private fun place(from: File, to: File) {
        synchronized(this) {
            to.parentFile?.mkdirs()
            to.delete()
            from.copyTo(to, overwrite = true)
            to.setReadOnly()
            loaded = null
        }
    }

    private fun writeReplacing(to: File, bytes: ByteArray) {
        to.delete()
        to.writeBytes(bytes)
    }

    // ---- Shosetsu's installed list ----

    private class InstalledScript(
        val id: String,
        val name: String,
        val lang: String,
        val version: String,
        val repoUrl: String,
        val imageUrl: String?,
    )

    private fun readShosetsu(): List<InstalledScript> {
        val file = File(root, "shosetsu/installed.json")
        if (!file.isFile) return emptyList()
        return try {
            json.parseToJsonElement(file.readText()).jsonArray.mapNotNull { e ->
                val o = e.jsonObject
                InstalledScript(
                    id = o["id"]?.text() ?: return@mapNotNull null,
                    name = o["name"]?.text() ?: "",
                    lang = o["lang"]?.text() ?: "en",
                    version = o["version"]?.text() ?: "0.0.0",
                    repoUrl = o["repoUrl"]?.text() ?: "",
                    imageUrl = o["imageUrl"]?.text(),
                )
            }
        } catch (_: Exception) {
            emptyList()
        }
    }

    private fun writeShosetsu(list: List<InstalledScript>) {
        val file = File(root, "shosetsu/installed.json").also { it.parentFile?.mkdirs() }
        file.writeText(
            buildJsonArray {
                for (s in list) add(buildJsonObject {
                    put("id", s.id); put("name", s.name); put("lang", s.lang); put("version", s.version)
                    put("repoUrl", s.repoUrl); put("imageUrl", s.imageUrl)
                })
            }.toString(),
        )
    }
}
