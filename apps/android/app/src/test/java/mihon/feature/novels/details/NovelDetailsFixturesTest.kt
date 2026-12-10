package mihon.feature.novels.details

import io.kotest.matchers.shouldBe
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import org.junit.jupiter.api.Test
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicInteger

/** `contracts/fixtures/novels/details`: details from catalogs, case by case. */
class NovelDetailsFixturesTest {

    private val folder = generateSequence(File(System.getProperty("user.dir")).absoluteFile) { it.parentFile }
        .map { File(it, "contracts/fixtures/novels/details") }
        .first { it.isDirectory }
    private val json = Json { ignoreUnknownKeys = true }

    private fun fixture(name: String) = json.parseToJsonElement(File(folder, name).readText()).jsonObject

    private fun response(name: String) = json.parseToJsonElement(File(folder, "responses/$name").readText()).jsonObject

    private fun JsonElement?.text(): String? = if (this == null || this is JsonNull) null else jsonPrimitive.content

    private fun JsonObject.cases(key: String = "cases") = getValue(key).jsonArray.map { it.jsonObject }

    private fun candidate(o: JsonObject) = CatalogDetails(
        catalog = DetailsCatalog.fromKey(o["catalog"].text()!!)!!,
        id = o["id"].text()!!,
        title = o["title"].text()!!,
        authors = o["authors"]?.jsonArray.orEmpty().map { it.jsonPrimitive.content },
        year = o["year"]?.takeIf { it !is JsonNull }?.jsonPrimitive?.int,
        altTitles = o["altTitles"]?.jsonArray.orEmpty().map { it.jsonPrimitive.content },
    )

    @Test
    fun `the threshold is the fixture's`() {
        NovelDetailsRules.THRESHOLD shouldBe fixture("match-cases.json").getValue("threshold").jsonPrimitive.int
    }

    @Test
    fun `match cases score every candidate and pick the best at the threshold`() {
        for (case in fixture("match-cases.json").cases()) {
            val q = case.getValue("query").jsonObject
            val query = DetailsQuery(q["title"].text()!!, q["author"].text(), q["year"].text()?.toIntOrNull())
            val candidates = case.getValue("candidates").jsonArray.map { candidate(it.jsonObject) }
            val name = case["name"].text()
            candidates.map { NovelDetailsRules.score(query, it) } shouldBe
                case.getValue("scores").jsonArray.map { it.jsonPrimitive.int }.also { println(name) }
            NovelDetailsRules.bestMatch(query, candidates)?.id shouldBe case["match"].text()
        }
    }

    @Test
    fun `link cases`() {
        val file = fixture("link-cases.json")
        file["provider"].text() shouldBe NovelDetailsRules.LINK_PROVIDER
        for (case in file.cases("links")) {
            val existing = NovelDetailsRules.parseLink(case["existing"].text())
            val candidate = NovelDetailsRules.parseLink(case["candidate"].text()) as DetailsLink.Linked
            val written = when (case["action"].text()) {
                "auto" -> NovelDetailsRules.afterAuto(existing, candidate)
                "manual" -> NovelDetailsRules.afterManual(candidate)
                else -> NovelDetailsRules.afterUnlink()
            }?.let(NovelDetailsRules::formatLink)
            written shouldBe case["written"].text()
        }
    }

    @Test
    fun `cache cases`() {
        val file = fixture("cache-cases.json")
        NovelDetailsRules.TTL_DAYS shouldBe file.getValue("ttlDays").jsonPrimitive.long
        NovelDetailsRules.NO_MATCH_TTL_DAYS shouldBe file.getValue("noMatchTtlDays").jsonPrimitive.long
        val now = 1_000_000_000_000L
        for (case in file.cases()) {
            val link = NovelDetailsRules.parseLink(case["link"].text())
            val entry = case["entry"]?.takeIf { it !is JsonNull }?.jsonObject
            val ref = entry?.get("details").text()
            val details = ref?.let {
                val (catalog, id) = it.split(':')
                CatalogDetails(DetailsCatalog.fromKey(catalog)!!, id, "T")
            }
            val age = entry?.get("ageHours")?.jsonPrimitive?.long ?: 0
            val got = NovelDetailsRules.freshness(entry != null, details, now - age * 3_600_000, link, now)
            got.name.lowercase() shouldBe case["expected"].text()
        }
    }

    private fun parse(name: String, answer: JsonObject): Any? = when (name) {
        "openLibrarySearch" -> NovelCatalogParsers.parseOpenLibrary(answer)
        "openLibraryWork" -> NovelCatalogParsers.parseOpenLibraryWork(answer)
        "googleBooksSearch" -> NovelCatalogParsers.parseGoogleBooks(answer)
        "googleBooksVolume" -> NovelCatalogParsers.parseGoogleVolume(answer)
        "anilistSearch" -> NovelCatalogParsers.parseAnilist(answer)
        "anilistMedia" -> NovelCatalogParsers.parseAnilistMedia(answer)
        else -> error(name)
    }

    @Test
    fun `parsers read the recorded answers`() {
        for (case in fixture("parse-cases.json").cases()) {
            val got = parse(case["parser"].text()!!, response(case["response"].text()!!))
            val expected = case.getValue("expected")
            val want: Any? = when (expected) {
                is JsonArray -> expected.map { json.decodeFromJsonElement(CatalogDetails.serializer(), it) }
                is JsonObject -> json.decodeFromJsonElement(CatalogDetails.serializer(), expected)
                else -> expected.text()
            }
            got shouldBe want
        }
    }

    @Test
    fun `series come from a trailing bracket`() {
        for (case in fixture("parse-cases.json").cases("series")) {
            val want = case["series"]?.takeIf { it !is JsonNull }
                ?.let { json.decodeFromJsonElement(DetailsSeries.serializer(), it) }
            NovelCatalogParsers.seriesFromTitle(case["title"].text()!!) shouldBe want
        }
    }

    @Test
    fun `descriptions become plain text`() {
        for (case in fixture("parse-cases.json").cases("text")) {
            NovelCatalogParsers.cleanText(case["in"].text()!!) shouldBe case["out"].text()
        }
    }

    @Test
    fun `fill cases`() {
        val file = fixture("fill-cases.json")
        NovelDetailsRules.SHORT_DESCRIPTION shouldBe file.getValue("shortDescription").jsonPrimitive.int
        NovelDetailsRules.MAX_GENRES shouldBe file.getValue("maxGenres").jsonPrimitive.int
        for (case in file.cases()) {
            val e = case.getValue("entry").jsonObject
            val entry = EntryFields(
                e["description"].text(),
                e["genres"]!!.jsonArray.map { it.jsonPrimitive.content },
                e["coverUrl"].text(),
            )
            val details = case["details"]?.takeIf { it !is JsonNull }
                ?.let { json.decodeFromJsonElement(CatalogDetails.serializer(), it) }
            val got = NovelDetailsFill.merge(entry, details)
            val x = case.getValue("expected").jsonObject
            val label = case["name"].text()
            fun from(key: String) = x[key].text()?.uppercase()

            "$label ${got.description}" shouldBe "$label ${x["description"].text()}"
            got.descriptionFrom?.name shouldBe from("descriptionFrom")
            got.genres shouldBe x.getValue("genres").jsonArray.map { it.jsonPrimitive.content }
            got.genresFrom?.name shouldBe from("genresFrom")
            got.coverUrl shouldBe x["coverUrl"].text()
            got.coverFrom?.name shouldBe from("coverFrom")
            got.coverFallback shouldBe x["coverFallback"].text()
            got.rows.map { it.label to it.value } shouldBe x.getValue("rows").jsonArray.map {
                it.jsonObject["label"].text()!! to it.jsonObject["value"].text()!!
            }
            val stars = x["stars"]?.takeIf { it !is JsonNull }?.jsonObject
            got.stars shouldBe
                stars?.let {
                    Stars(it.getValue("full").jsonPrimitive.int, it["half"]!!.jsonPrimitive.content.toBoolean())
                }
            got.source shouldBe x["source"].text()
            got.sourceUrl shouldBe x["sourceUrl"].text()
        }
    }

    @Test
    fun `cover cases`() {
        for (case in fixture("cover-cases.json").cases()) {
            val entry = NovelDetailsRules.EntryCover.valueOf(case["entry"].text()!!.uppercase())
            val catalog = when (val c = case["catalog"].text()) {
                "match" -> NovelDetailsRules.CatalogCoverState.MATCH
                "matchFailed" -> NovelDetailsRules.CatalogCoverState.MATCH_FAILED
                else -> NovelDetailsRules.CatalogCoverState.valueOf(c!!.uppercase())
            }
            val shown = NovelDetailsRules.pickCover(case["mode"].text() == "catalog", entry, catalog)
            "${case["name"].text()}: ${shown.name.lowercase()}" shouldBe
                "${case["name"].text()}: ${case["shown"].text()}"
        }
    }

    @Test
    fun `the lookup queue keeps two in flight, in order, once per key, and retries a failure`() = runBlocking {
        val file = fixture("cover-cases.json").getValue("queue").jsonObject
        NovelDetailsRules.MAX_IN_FLIGHT shouldBe file.getValue("maxInFlight").jsonPrimitive.int
        val gates = HashMap<String, CompletableDeferred<String?>>()
        val started = CopyOnWriteArrayList<String>()
        val running = AtomicInteger()
        val peak = AtomicInteger()
        val done = CopyOnWriteArrayList<String>()
        val queue = LookupQueue<String?>(
            CoroutineScope(Dispatchers.Default),
            2,
            run = { key ->
                started.add(key)
                // The count is taken once: `updateAndGet` re-runs its lambda when two threads collide.
                val now = running.incrementAndGet()
                peak.updateAndGet { maxOf(it, now) }
                try {
                    gates.getValue(key).await()
                } finally {
                    running.decrementAndGet()
                }
            },
            done = { key, _ -> done.add(key) },
        )
        listOf("a", "b", "c", "d").forEach { gates[it] = CompletableDeferred() }
        listOf("a", "b", "c", "d", "a").forEach(queue::ask)
        withTimeout(5000) { while (started.size < 2) kotlinx.coroutines.delay(5) }
        started.toSet() shouldBe setOf("a", "b")
        gates.getValue("a").complete("x")
        withTimeout(5000) { while (started.size < 3) kotlinx.coroutines.delay(5) }
        started[2] shouldBe "c"
        listOf("b", "c", "d").forEach { gates.getValue(it).complete(null) }
        withTimeout(5000) { while (done.size < 4) kotlinx.coroutines.delay(5) }
        peak.get() shouldBe 2
        started[3] shouldBe "d"
        queue.ask("a")
        kotlinx.coroutines.delay(50)
        started.size shouldBe 4

        var fail = true
        val retry = LookupQueue<String?>(
            CoroutineScope(Dispatchers.Default),
            2,
            run = { if (fail) error("offline") else "cover" },
            done = { key, _ -> done.add("r$key") },
        )
        retry.ask("k")
        kotlinx.coroutines.delay(100)
        done.contains("rk") shouldBe false
        fail = false
        retry.ask("k")
        withTimeout(5000) { while (!done.contains("rk")) kotlinx.coroutines.delay(5) }
    }
}
