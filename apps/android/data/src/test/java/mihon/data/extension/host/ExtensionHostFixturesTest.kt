package mihon.data.extension.host

import eu.kanade.tachiyomi.extension.model.Extension
import eu.kanade.tachiyomi.source.model.Filter
import eu.kanade.tachiyomi.source.model.FilterList
import eu.kanade.tachiyomi.source.online.HttpSource
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.double
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.float
import kotlinx.serialization.json.floatOrNull
import kotlinx.serialization.json.int
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import kotlinx.serialization.json.put
import kotlinx.serialization.protobuf.ProtoBuf
import mihon.data.extension.model.toAvailableExtensions
import mihon.domain.extension.model.ContentWarning
import mihon.domain.extension.model.ExtensionStore
import org.junit.jupiter.api.Test
import java.io.File

/** `contracts/fixtures/extension-host`: the rules every extension host follows, Android being the reference. */
class ExtensionHostFixturesTest {

    // The app's Json (AppBindings.providesJson)
    private val json = Json {
        ignoreUnknownKeys = true
        explicitNulls = false
    }

    private fun fixture(name: String): JsonObject =
        Json.parseToJsonElement(File(System.getProperty("yorin.extensionHost.fixtures"), name).readText()).jsonObject

    private val JsonElement.str get() = jsonPrimitive.content
    private val JsonElement.strOrNull get() = (this as? JsonPrimitive)?.takeUnless { it is JsonNull }?.content

    @Test
    fun `source ids are Mihon's generateId`() {
        val cases = fixture("source-ids.json")["cases"]!!.jsonArray
        cases.size shouldBe 17
        cases.map { it.jsonObject }.forEach { case ->
            val source = IdSource(case["source"]!!.str, case["lang"]!!.str, case["versionId"]!!.jsonPrimitive.int)
            withClue(case["name"]!!.str) {
                source.id.toString() shouldBe case["id"]!!.str
                source.idFor(source.name, source.lang, source.versionId).toString() shouldBe case["id"]!!.str
            }
        }
    }

    @Test
    fun `repository indexes`() {
        val fixture = fixture("repo-index.json")
        fixture["index"]!!.jsonArray.map { it.jsonObject }.forEach { case ->
            val url = case["url"]!!.str
            val body = case["body"]!!.str
            val expect = case["expect"]!!.jsonObject
            withClue(case["name"]!!.str) {
                when (expect["kind"]!!.str) {
                    "error" -> shouldThrow<IllegalArgumentException> { ExtensionIndex.read(json, url, body) }
                    "follow" -> ExtensionIndex.read(json, url, body) shouldBe
                        ExtensionIndex.Result.Follow(expect["url"]!!.str)
                    "legacyList" -> ExtensionIndex.read(json, url, body) shouldBe
                        ExtensionIndex.Result.LegacyList(expect["repoUrl"]!!.str)
                    "store" -> {
                        val read = ExtensionIndex.read(json, url, body) as ExtensionIndex.Result.Store
                        read.store shouldBe store(expect["store"]!!.jsonObject)
                        val extensions = read.extensionList?.let {
                            it.toAvailableExtensions(read.store)
                        }
                        extensions?.let(::encode) shouldBe expect["extensions"]?.let(::normalise)
                    }
                    else -> error("unknown kind")
                }
            }
        }
        fixture["extensions"]!!.jsonArray.map { it.jsonObject }.forEach { case ->
            val store = store(case["store"]!!.jsonObject)
            val body = case["body"]!!.str
            withClue(case["name"]!!.str) {
                val extensions = if (store.isLegacy) {
                    ExtensionIndex.legacyExtensions(json, store, body)
                } else {
                    ExtensionIndex.storeExtensions(json, store, body)
                }
                encode(extensions) shouldBe normalise(case["expect"]!!)
            }
        }
    }

    private fun bytes(file: String) =
        File(File(System.getProperty("yorin.extensionHost.fixtures"), "index-v2"), file).readBytes()

    @Test
    fun `protobuf store indexes (index_v2)`() {
        val fixture = fixture("repo-index-v2.json")
        fixture["index"]!!.jsonArray.map { it.jsonObject }.forEach { case ->
            val url = case["url"]!!.str
            val data = bytes(case["file"]!!.str)
            val expect = case["expect"]!!.jsonObject
            withClue(case["name"]!!.str) {
                when (expect["kind"]!!.str) {
                    "error" -> shouldThrow<IllegalArgumentException> {
                        ExtensionIndex.read(json, ProtoBuf, url, data)
                    }
                    "store" -> {
                        val read = ExtensionIndex.read(json, ProtoBuf, url, data) as ExtensionIndex.Result.Store
                        read.store shouldBe store(expect["store"]!!.jsonObject)
                        read.extensionList?.toAvailableExtensions(read.store)?.let(::encode) shouldBe
                            expect["extensions"]?.let(::normalise)
                    }
                    else -> error("unknown kind")
                }
            }
        }
        fixture["extensions"]!!.jsonArray.map { it.jsonObject }.forEach { case ->
            val store = store(case["store"]!!.jsonObject)
            withClue(case["name"]!!.str) {
                encode(ExtensionIndex.storeExtensions(json, ProtoBuf, store, bytes(case["file"]!!.str))) shouldBe
                    normalise(case["expect"]!!)
            }
        }
    }

    @Test
    fun `repositories end to end`() {
        fixture("repo-resolve.json")["cases"]!!.jsonArray.map { it.jsonObject }.forEach { case ->
            val responses = case["responses"]!!.jsonObject
            val get: suspend (String) -> RepoRedirects.Answer = { url ->
                val r = responses[url]?.jsonObject
                val status = r?.get("status")?.jsonPrimitive?.int ?: 404
                val body = r?.get("file")?.let { bytes(it.str) } ?: r?.get("body")?.str?.toByteArray() ?: ByteArray(0)
                RepoRedirects.Answer(status, r?.get("location")?.strOrNull, body)
            }
            val expect = case["expect"]!!.jsonObject
            withClue(case["name"]!!.str) {
                val outcome = runBlocking {
                    runCatching { ExtensionIndex.resolve(json, ProtoBuf, case["url"]!!.str, get) }
                }
                val error = expect["error"]?.str
                if (error != null) {
                    val code = when (val e = outcome.exceptionOrNull()) {
                        is RepoRedirects.FetchException -> e.code
                        is IllegalArgumentException -> "badRepository"
                        else -> "no error: ${outcome.getOrNull()?.first}"
                    }
                    code shouldBe error
                } else {
                    val (store, extensions) = outcome.getOrThrow()
                    val s = expect["store"]!!.jsonObject
                    store.indexUrl shouldBe s["indexUrl"]!!.str
                    store.name shouldBe s["name"]!!.str
                    store.isLegacy shouldBe s["isLegacy"]!!.jsonPrimitive.boolean
                    store.extensionListUrl shouldBe s["extensionListUrl"]?.strOrNull
                    extensions.map { it.pkgName } shouldBe expect["packages"]!!.jsonArray.map { it.str }
                }
            }
        }
    }

    @Test
    fun `repository redirects`() {
        val fixture = fixture("redirects.json")
        fixture["maxRedirects"]!!.jsonPrimitive.int shouldBe RepoRedirects.MAX_REDIRECTS
        fixture["cases"]!!.jsonArray.map { it.jsonObject }.forEach { case ->
            val next = RepoRedirects.next(
                from = case["from"]!!.str,
                status = case["status"]!!.jsonPrimitive.int,
                location = case["location"]?.strOrNull,
                hop = case["hop"]!!.jsonPrimitive.int,
            )
            val expect = case["expect"]!!.jsonObject
            withClue(case["name"]!!.str) {
                next shouldBe when {
                    "follow" in expect -> RepoRedirects.Next.Follow(expect["follow"]!!.str)
                    "error" in expect -> RepoRedirects.Next.Refuse(expect["error"]!!.str)
                    else -> RepoRedirects.Next.Done
                }
            }
        }
    }

    private fun store(o: JsonObject) = ExtensionStore(
        indexUrl = o["indexUrl"]!!.str,
        name = o["name"]!!.str,
        badgeLabel = o["badgeLabel"]!!.str,
        signingKey = o["signingKey"]!!.str,
        contact = ExtensionStore.Contact(website = o["website"]!!.str, discord = o["discord"]?.strOrNull),
        isLegacy = o["isLegacy"]!!.jsonPrimitive.boolean,
        extensionListUrl = o["extensionListUrl"]?.strOrNull,
    )

    private fun encode(extensions: List<Extension.Available>, withFamily: Boolean = false): JsonArray = buildJsonArray {
        extensions.forEach { e ->
            add(
                buildJsonObject {
                    put("name", e.name)
                    put("pkg", e.pkgName)
                    put("apkUrl", e.apkUrl)
                    put("iconUrl", e.iconUrl)
                    put("libVersion", e.libVersion)
                    put("versionCode", e.versionCode)
                    put("versionName", e.versionName)
                    put("lang", e.lang)
                    put("contentWarning", e.contentWarning.name)
                    if (withFamily) put("family", ExtensionFamily.of(e.pkgName, e.libVersion).code)
                    put(
                        "sources",
                        buildJsonArray {
                            e.sources.forEach { s ->
                                add(
                                    buildJsonObject {
                                        put("id", s.id.toString())
                                        put("name", s.name)
                                        put("lang", s.lang)
                                        put("baseUrl", s.baseUrl)
                                    },
                                )
                            }
                        },
                    )
                },
            )
        }
    }

    /** Expected extensions with libVersion and versionCode as the numbers [encode] writes. */
    private fun normalise(expected: JsonElement): JsonArray = JsonArray(
        expected.jsonArray.map { e ->
            JsonObject(
                e.jsonObject.toMutableMap().apply {
                    put("libVersion", JsonPrimitive(e.jsonObject["libVersion"]!!.jsonPrimitive.double))
                    put("versionCode", JsonPrimitive(e.jsonObject["versionCode"]!!.jsonPrimitive.long))
                },
            )
        },
    )

    @Test
    fun `filter lists encode and take a state`() {
        val fixture = fixture("filters.json")
        fixture["encode"]!!.jsonArray.map { it.jsonObject }.forEach { case ->
            withClue(case["name"]!!.str) {
                val filters = FilterList(case["filters"]!!.jsonArray.map(::filter))
                FilterJson.encode(filters) shouldBe case["filters"]
            }
        }
        fixture["apply"]!!.jsonArray.map { it.jsonObject }.forEach { case ->
            withClue(case["name"]!!.str) {
                val filters = case["filters"]!!.jsonArray.map(::filter)
                FilterJson.apply(filters, case["state"]!!.jsonArray)
                FilterJson.encode(filters) shouldBe case["expect"]
            }
        }
    }

    /** A source's filter, built from its fixture form. */
    private fun filter(element: JsonElement): Filter<*> {
        val o = element.jsonObject
        val name = o["name"]!!.str
        val values = o["values"]?.jsonArray?.map { it.str }?.toTypedArray()
        val state = o["state"]
        return when (o["type"]!!.str) {
            "header" -> Filter.Header(name)
            "separator" -> Filter.Separator(name)
            "text" -> object : Filter.Text(name, state!!.str) {}
            "checkbox" -> object : Filter.CheckBox(name, state!!.jsonPrimitive.boolean) {}
            "tristate" -> object : Filter.TriState(name, state!!.jsonPrimitive.int) {}
            "select" -> object : Filter.Select<String>(name, values!!, state!!.jsonPrimitive.int) {}
            "sort" -> object : Filter.Sort(
                name,
                values!!,
                (state as? JsonObject)?.let {
                    Selection(it["index"]!!.jsonPrimitive.int, it["ascending"]!!.jsonPrimitive.boolean)
                },
            ) {}
            "group" -> object : Filter.Group<Filter<*>>(name, state!!.jsonArray.map(::filter)) {}
            else -> error("unknown filter type")
        }
    }

    @Test
    fun `support check`() {
        val fixture = fixture("support-check.json")
        fixture["supportedLibVersions"]!!.jsonArray.map { it.jsonPrimitive.double } shouldBe
            ExtensionSupport.SUPPORTED_LIB_VERSIONS
        fixture["cases"]!!.jsonArray.map { it.jsonObject }.forEach { case ->
            val ext = case["extension"]!!.jsonObject
            val meta = ext["metaData"] as? JsonObject
            val signatures = ext["signatures"]!!.jsonArray.map { it.str }
            val storeKeys = case["storeSigningKeys"]!!.jsonArray.map { it.str }
            val trusted = case["trustedExtensions"]!!.jsonArray.map { it.str }.toSet()
            val allowed = (case["allowedContentWarnings"] as? JsonArray)?.map {
                ContentWarning.valueOf(it.str)
            }?.toSet()
            val verdict = ExtensionSupport.check(
                metadata = meta?.let {
                    ExtensionSupport.Metadata(
                        extensionLib = it["tachiyomix.extensionLib"]?.jsonPrimitive?.float,
                        sourceClass = it["tachiyomi.extension.class"]?.str,
                        nsfw = it["tachiyomi.extension.nsfw"]?.jsonPrimitive?.int,
                        contentWarning = it["tachiyomix.contentWarning"]?.jsonPrimitive?.int,
                    )
                },
                versionName = ext["versionName"]?.str,
                signatures = signatures,
                isTrusted = {
                    ExtensionSupport.isTrusted(
                        pkgName = ext["pkgName"]!!.str,
                        versionCode = ext["versionCode"]!!.jsonPrimitive.long,
                        signatures = signatures,
                        storeSigningKeys = storeKeys,
                        trustedExtensions = trusted,
                    )
                },
                allowedContentWarnings = allowed,
            )
            val expect = case["expect"]!!.jsonObject
            withClue(case["name"]!!.str) {
                verdict.reason.code shouldBe expect["reason"]!!.str
                verdict.supported shouldBe expect["supported"]!!.jsonPrimitive.boolean
                verdict.libVersion shouldBe (expect["libVersion"] as? JsonPrimitive)?.takeUnless { it is JsonNull }
                    ?.double
                verdict.contentWarning.name shouldBe expect["contentWarning"]!!.str
            }
        }
    }

    @Test
    fun `support check by family`() {
        val fixture = fixture("support-check.json")
        fixture["supportedAnimeLibVersions"]!!.jsonArray.map { it.jsonPrimitive.double } shouldBe
            ExtensionSupport.SUPPORTED_ANIME_LIB_VERSIONS
        val cases = fixture["familyCases"]!!.jsonArray.map { it.jsonObject }
        cases.size shouldBe 27
        cases.forEach { case ->
            val ext = case["extension"]!!.jsonObject
            val expect = case["expect"]!!.jsonObject
            val family = ExtensionFamily.ofFeatures(ext["features"]!!.jsonArray.map { it.str })
            withClue(case["name"]!!.str) {
                family?.code shouldBe expect["family"]?.strOrNull
                if (family == null) return@withClue
                val keys = family.keys
                val signatures = ext["signatures"]!!.jsonArray.map { it.str }
                val storeKeys = case["storeSigningKeys"]!!.jsonArray.map { it.str }
                val trusted = case["trustedExtensions"]!!.jsonArray.map { it.str }.toSet()
                val allowed = (case["allowedContentWarnings"] as? JsonArray)?.map {
                    ContentWarning.valueOf(it.str)
                }?.toSet()
                val verdict = ExtensionSupport.check(
                    // As the loaders read the Bundle: Mihon's lib with getFloat, Aniyomi's with getInt
                    metadata = (ext["metaData"] as? JsonObject)?.let {
                        val lib = it[keys.extensionLib]?.jsonPrimitive
                        ExtensionSupport.Metadata(
                            extensionLib = if (family == ExtensionFamily.ANIME) {
                                (lib?.takeUnless { p -> '.' in p.content }?.intOrNull ?: 0).toFloat()
                            } else {
                                lib?.floatOrNull
                            },
                            sourceClass = it[keys.sourceClass]?.str,
                            nsfw = it[keys.nsfw]?.jsonPrimitive?.int,
                            contentWarning = it[keys.contentWarning]?.jsonPrimitive?.int,
                        )
                    },
                    versionName = ext["versionName"]?.str,
                    signatures = signatures,
                    isTrusted = {
                        ExtensionSupport.isTrusted(
                            pkgName = ext["pkgName"]!!.str,
                            versionCode = ext["versionCode"]!!.jsonPrimitive.long,
                            signatures = signatures,
                            storeSigningKeys = storeKeys,
                            trustedExtensions = trusted,
                        )
                    },
                    allowedContentWarnings = allowed,
                    family = family,
                )
                verdict.reason.code shouldBe expect["reason"]!!.str
                verdict.supported shouldBe expect["supported"]!!.jsonPrimitive.boolean
                verdict.libVersion shouldBe (expect["libVersion"] as? JsonPrimitive)?.doubleOrNull
                verdict.contentWarning.name shouldBe expect["contentWarning"]!!.str
            }
        }
    }

    @Test
    fun `repository families`() {
        val fixture = fixture("repo-index.json")
        fixture["families"]!!.jsonArray.map { it.jsonObject }.forEach { case ->
            withClue(case["name"]!!.str) {
                ExtensionFamily.of(case["pkg"]!!.str, case["libVersion"]!!.jsonPrimitive.double).code shouldBe
                    case["expect"]!!.str
            }
        }
        val anime = fixture["animeExtensions"]!!.jsonArray.map { it.jsonObject }
        anime.size shouldBe 2
        anime.forEach { case ->
            val store = store(case["store"]!!.jsonObject)
            val body = case["body"]!!.str
            withClue(case["name"]!!.str) {
                val extensions = if (store.isLegacy) {
                    ExtensionIndex.legacyExtensions(json, store, body)
                } else {
                    ExtensionIndex.storeExtensions(json, store, body)
                }
                encode(extensions, withFamily = true) shouldBe normalise(case["expect"]!!)
            }
        }
    }

    private class IdSource(override val name: String, override val lang: String, override val versionId: Int) :
        HttpSource() {
        override val baseUrl = "https://example.org"
        override val supportsLatest = false

        fun idFor(name: String, lang: String, versionId: Int) = generateId(name, lang, versionId)
    }
}
