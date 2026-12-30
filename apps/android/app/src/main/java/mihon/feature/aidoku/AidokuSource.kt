package mihon.feature.aidoku

import android.text.InputType
import androidx.preference.EditTextPreference
import androidx.preference.ListPreference
import androidx.preference.MultiSelectListPreference
import androidx.preference.Preference
import androidx.preference.PreferenceDataStore
import androidx.preference.PreferenceScreen
import androidx.preference.SwitchPreferenceCompat
import eu.kanade.tachiyomi.source.ConfigurableSource
import eu.kanade.tachiyomi.source.model.FilterList
import eu.kanade.tachiyomi.source.model.MangasPage
import eu.kanade.tachiyomi.source.model.Page
import eu.kanade.tachiyomi.source.model.SChapter
import eu.kanade.tachiyomi.source.model.SManga
import eu.kanade.tachiyomi.source.model.SMangaUpdate
import eu.kanade.tachiyomi.source.online.HttpSource
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import kotlinx.serialization.KSerializer
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import mihon.feature.jssources.JsFilters
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.Interceptor
import okhttp3.MediaType.Companion.toMediaTypeOrNull
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import tachiyomi.core.common.i18n.stringResource
import tachiyomi.i18n.MR

/**
 * A source that lives in an Aidoku `.aix` package. To the rest of the app it is an ordinary [HttpSource]; every call
 * goes to the WebAssembly in the Rust engine ([AidokuNative]), which fetches through [AidokuHost].
 *
 * A title's `url` is the source's manga key; a chapter's `url` is the manga key and chapter key joined by a tab, as
 * on iOS and desktop, so backups match.
 */
class AidokuSource internal constructor(
    private val info: AidokuSourceInfo,
    private val baseClient: () -> OkHttpClient,
) : HttpSource(), ConfigurableSource {

    /** The package id (`en.example`), which the source keeps across updates. */
    val packageId: String get() = info.packageId

    override val id: Long = info.id
    override val name: String = info.name
    override val lang: String = info.lang
    override val baseUrl: String = info.baseUrl.trimEnd('/')
    override val supportsLatest: Boolean = info.supportsLatest

    /** Images go through the engine (its image request, chapter archives and image processing), not a plain GET. */
    override val client: OkHttpClient by lazy {
        baseClient().newBuilder().apply { interceptors().add(0, ImageInterceptor()) }.build()
    }

    override suspend fun getPopularManga(page: Int): MangasPage =
        call("popular", AidokuMangasPage.serializer(), "page" to JsonPrimitive(page)).toMangasPage()

    override suspend fun getLatestUpdates(page: Int): MangasPage {
        if (!supportsLatest) throw UnsupportedOperationException("Latest updates")
        return call("latest", AidokuMangasPage.serializer(), "page" to JsonPrimitive(page)).toMangasPage()
    }

    override suspend fun getSearchManga(page: Int, query: String, filters: FilterList): MangasPage = call(
        "search",
        AidokuMangasPage.serializer(),
        "page" to JsonPrimitive(page),
        "query" to JsonPrimitive(query),
        "filters" to if (filters.isEmpty()) JsonNull else JsFilters.toJson(filters),
    ).toMangasPage()

    /** The filters come from the package and its `get_filters`; the browse screen asks for them off the main thread. */
    override fun getFilterList(): FilterList = runCatching {
        runBlocking {
            JsFilters.fromJson(aidokuJson.parseToJsonElement(invoke("filters", emptyMap())).jsonArray)
        }
    }.getOrElse { FilterList() }

    override suspend fun getMangaUpdate(
        manga: SManga,
        chapters: List<SChapter>,
        fetchDetails: Boolean,
        fetchChapters: Boolean,
    ): SMangaUpdate {
        val update = call(
            "update",
            AidokuMangaUpdate.serializer(),
            "manga" to aidokuJson.encodeToJsonElement(AidokuManga.serializer(), AidokuManga.from(manga)),
            "details" to JsonPrimitive(fetchDetails),
            "chapters" to JsonPrimitive(fetchChapters),
        )
        val updated = update.manga?.toSManga()?.also { it.memo = manga.memo } ?: manga
        return SMangaUpdate(updated, update.chapters.map { it.toSChapter() })
    }

    override suspend fun getPageList(chapter: SChapter): List<Page> = call(
        "pages",
        ListSerializer(AidokuPage.serializer()),
        "url" to JsonPrimitive(chapter.url),
        "name" to JsonPrimitive(chapter.name),
        "number" to JsonPrimitive(chapter.chapter_number),
    ).mapIndexed { index, page -> Page(index, page.url, page.imageUrl) }

    /** A request [ImageInterceptor] answers itself: the address only has to be one OkHttp accepts. */
    override fun imageRequest(page: Page): Request {
        val imageUrl = page.imageUrl.orEmpty()
        val url = imageUrl.toHttpUrlOrNull() ?: PLACEHOLDER.toHttpUrlOrNull()!!
        return Request.Builder()
            .url(url)
            .tag(ImageTag::class.java, ImageTag(page.url, imageUrl))
            .build()
    }

    private class ImageTag(val pageUrl: String, val imageUrl: String)

    private inner class ImageInterceptor : Interceptor {
        override fun intercept(chain: Interceptor.Chain): Response {
            val request = chain.request()
            val tag = request.tag(ImageTag::class.java) ?: return chain.proceed(request)
            val bytes = AidokuNative.image(id, tag.pageUrl, tag.imageUrl)
            return Response.Builder()
                .request(request)
                .protocol(Protocol.HTTP_1_1)
                .code(200)
                .message("OK")
                .body(bytes.toResponseBody(sniff(bytes)))
                .build()
        }
    }

    override fun setupPreferenceScreen(screen: PreferenceScreen) {
        val settings = runCatching {
            runBlocking { aidokuJson.parseToJsonElement(invoke("settings", emptyMap())).jsonArray }
        }.getOrElse { JsonArray(emptyList()) }
        settings.forEach { preference(screen, it.jsonObject)?.let(screen::addPreference) }
    }

    private fun preference(screen: PreferenceScreen, json: JsonObject): Preference? {
        val key = json.string("key") ?: return null
        val title = json.string("title").orEmpty()
        val options = (json["options"] as? JsonArray)?.map { it.jsonObject }.orEmpty()
        val titles = options.map { it.string("title").orEmpty() }.toTypedArray()
        val values = options.map { it["value"]?.jsonPrimitive?.content.orEmpty() }.toTypedArray()
        val preference: Preference = when (json.string("kind")) {
            "toggle" -> SwitchPreferenceCompat(screen.context).apply { summary = json.string("subtitle") }
            "select", "segment" -> ListPreference(screen.context).apply {
                entries = titles
                entryValues = values
                summary = "%s"
            }
            "multi-select" -> MultiSelectListPreference(screen.context).apply {
                entries = titles
                entryValues = values
            }
            "stepper" -> EditTextPreference(screen.context).apply {
                dialogTitle = title
                summaryProvider = EditTextPreference.SimpleSummaryProvider.getInstance()
                setOnBindEditTextListener {
                    it.inputType = InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_FLAG_DECIMAL or
                        InputType.TYPE_NUMBER_FLAG_SIGNED
                }
            }
            "text", "list" -> EditTextPreference(screen.context).apply {
                dialogTitle = title
                summary = json.string("placeholder")?.ifEmpty { null }
            }
            else -> Preference(screen.context).apply {
                isEnabled = false
                summary = screen.context.stringResource(MR.strings.aidoku_setting_unsupported)
            }
        }
        return preference.apply {
            this.key = key
            this.title = title
            isIconSpaceReserved = false
            if (json.string("kind") != "unsupported") {
                preferenceDataStore = SettingStore(json)
            }
        }
    }

    /** Reads and writes one setting through the engine, which keeps its own type for the value. */
    private inner class SettingStore(private val setting: JsonObject) : PreferenceDataStore() {
        private val kind = setting.string("kind")
        private var current: JsonElement = setting["value"] ?: JsonNull

        private fun store(key: String, value: JsonElement) {
            current = value
            runBlocking {
                invoke("setSetting", mapOf("key" to JsonPrimitive(key), "value" to value))
            }
        }

        override fun getString(key: String, defValue: String?): String? = when (val v = current) {
            is JsonPrimitive -> when {
                v is JsonNull -> defValue
                kind == "stepper" -> v.content.removeSuffix(".0")
                else -> v.content
            }
            is JsonArray -> v.joinToString(", ") { it.jsonPrimitive.content }
            else -> defValue
        }

        override fun putString(key: String, value: String?) {
            val element = when {
                value == null -> JsonNull
                kind == "segment" -> JsonPrimitive(value.toIntOrNull() ?: 0)
                kind == "stepper" ->
                    JsonPrimitive(value.toDoubleOrNull() ?: setting["min"]?.jsonPrimitive?.doubleOrNull ?: 0.0)
                kind == "list" ->
                    JsonArray(value.split(',').map { it.trim() }.filter { it.isNotEmpty() }.map(::JsonPrimitive))
                else -> JsonPrimitive(value)
            }
            store(key, element)
        }

        override fun getBoolean(key: String, defValue: Boolean): Boolean =
            (current as? JsonPrimitive)?.booleanOrNull ?: defValue

        override fun putBoolean(key: String, value: Boolean) = store(key, JsonPrimitive(value))

        override fun getStringSet(key: String, defValues: Set<String>?): Set<String>? =
            (current as? JsonArray)?.map { it.jsonPrimitive.content }?.toSet() ?: defValues

        override fun putStringSet(key: String, values: Set<String>?) =
            store(key, JsonArray((values ?: emptySet()).map(::JsonPrimitive)))
    }

    private suspend fun invoke(method: String, args: Map<String, JsonElement>): String = withContext(Dispatchers.IO) {
        AidokuNative.call(id, method, JsonObject(args).toString())
    }

    private suspend fun <T> call(
        method: String,
        serializer: KSerializer<T>,
        vararg args: Pair<String, JsonElement>,
    ): T = aidokuJson.decodeFromString(serializer, invoke(method, mapOf(*args)))

    private fun JsonObject.string(key: String): String? = (this[key] as? JsonPrimitive)?.contentOrNull

    private companion object {
        const val PLACEHOLDER = "https://aidoku.invalid/"

        fun sniff(bytes: ByteArray) = when {
            bytes.size > 3 && bytes[0] == 0x89.toByte() && bytes[1] == 'P'.code.toByte() -> "image/png"
            bytes.size > 2 && bytes[0] == 0xFF.toByte() && bytes[1] == 0xD8.toByte() -> "image/jpeg"
            bytes.size > 3 && bytes[0] == 'G'.code.toByte() && bytes[1] == 'I'.code.toByte() -> "image/gif"
            bytes.size > 11 && bytes[8] == 'W'.code.toByte() && bytes[9] == 'E'.code.toByte() -> "image/webp"
            else -> "image/*"
        }.toMediaTypeOrNull()
    }
}
