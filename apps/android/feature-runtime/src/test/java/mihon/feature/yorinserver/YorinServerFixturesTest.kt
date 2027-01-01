package mihon.feature.yorinserver

import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import mihon.feature.yorinserver.YorinServerRules.Answer
import mihon.feature.yorinserver.YorinServerRules.Pairing
import mihon.feature.yorinserver.YorinServerRules.ServerInfo
import org.junit.jupiter.api.Test
import java.io.File

/** `contracts/fixtures/yorin-server`: the Yorin Server client rules, Android being the first to pass them. */
class YorinServerFixturesTest {

    private fun fixture(name: String): JsonObject =
        Json.parseToJsonElement(File(System.getProperty("yorin.yorinServer.fixtures"), name).readText()).jsonObject

    private fun JsonObject.cases(key: String = "cases") = getValue(key).jsonArray.map { it.jsonObject }
    private val JsonElement.str get() = jsonPrimitive.content
    private val JsonElement?.strOrNull get() = (this as? JsonPrimitive)?.takeUnless { it is JsonNull }?.content
    private fun JsonObject.name() = getValue("name").str

    @Test
    fun pairing() {
        val fixture = fixture("pairing.json")
        val cases = fixture.cases()
        cases.size shouldBe 52
        val errors = fixture.getValue("errors").jsonArray.map { it.str }
        YorinServerRules.PairingError.entries.map { it.code } shouldBe errors
        cases.forEach { case ->
            val expect = case.getValue("expect").jsonObject
            withClue(case.name()) {
                when (val got = YorinServerRules.parsePairing(case.getValue("input").str)) {
                    is Pairing.Invalid -> buildJsonObject { put("error", got.error.code) } shouldBe expect
                    is Pairing.Address -> buildJsonObject {
                        put("baseUrl", got.baseUrl)
                        put("token", got.token)
                        put("remoteId", got.remoteId)
                        put("serverIdKey", YorinServerRules.serverIdKey(got.baseUrl))
                        put("serverId", got.serverId.toString())
                    } shouldBe expect
                }
            }
        }
        val tokens = fixture.cases("tokens")
        tokens.size shouldBe 9
        tokens.forEach { case ->
            withClue(case.name()) {
                YorinServerRules.token(case.getValue("input").str) shouldBe case["expect"].strOrNull
            }
        }
    }

    @Test
    fun `server info`() {
        val fixture = fixture("server-info.json")
        fixture.getValue("supportedApiVersion").jsonPrimitive.int shouldBe YorinServerRules.SUPPORTED_API_VERSION
        val cases = fixture.cases()
        cases.size shouldBe 31
        cases.forEach { case ->
            withClue(case.name()) {
                infoJson(YorinServerRules.parseInfo(case.getValue("body").str)) shouldBe case.getValue("expect")
            }
        }
    }

    private fun infoJson(info: ServerInfo): JsonObject = when (info) {
        ServerInfo.Invalid -> buildJsonObject { put("state", "invalid") }
        is ServerInfo.Read -> buildJsonObject {
            put("state", if (info.needsUpdate) "updateYorin" else "ok")
            put("remoteId", info.remoteId)
            put("name", info.name)
            put("version", info.version)
            put("apiVersion", info.apiVersion)
            put(
                "engines",
                JsonArray(
                    info.engines.map { e ->
                        buildJsonObject {
                            put("id", e.id)
                            put("status", e.status)
                            put("usable", e.usable)
                            put("extensions", e.extensions)
                            put("version", e.version)
                            put("downloadBytes", e.downloadBytes)
                            put("error", e.error)
                            put("messageKey", e.messageKey)
                        }
                    },
                ),
            )
            put("engineLabels", JsonArray(info.engineLabels.map(::JsonPrimitive)))
        }
    }

    @Test
    fun urls() {
        val cases = fixture("urls.json").cases()
        cases.size shouldBe 9
        cases.forEach { case ->
            val urls = YorinServerRules.Urls(case.getValue("baseUrl").str, case.getValue("token").str)
            val names = case.getValue("internalNames").jsonArray.map { it.str }
            withClue(case.name()) {
                buildJsonObject {
                    put("baseUrl", urls.baseUrl)
                    put("serverIdKey", YorinServerRules.serverIdKey(urls.baseUrl))
                    put("serverId", urls.serverId.toString())
                    put("info", urls.info)
                    put("bridgeStatus", urls.bridgeStatus)
                    put("bridgeRepos", urls.bridgeRepos)
                    put("bridgeAddons", urls.bridgeAddons)
                    put("suwayomiBase", urls.suwayomiBase)
                    put("suwayomiGraphql", urls.suwayomiGraphql)
                    put("suwayomiServerIdKey", urls.suwayomiServerIdKey)
                    put("suwayomiServerId", urls.suwayomiServerId.toString())
                    put("mihonCall", urls.mihonCall)
                    put(
                        "addons",
                        JsonArray(
                            names.map { n ->
                                buildJsonObject {
                                    put("internalName", n)
                                    put("manifestUrl", urls.manifestUrl(n))
                                    put("addonKey", urls.addonKey(n))
                                }
                            },
                        ),
                    )
                } shouldBe case.getValue("expect")
            }
        }
    }

    private fun answer(o: JsonElement?): Answer? {
        val obj = o as? JsonObject ?: return null
        if (obj["unreachable"]?.jsonPrimitive?.boolean == true) return Answer(null)
        return Answer(obj.getValue("status").jsonPrimitive.int, obj["body"].strOrNull.orEmpty())
    }

    @Test
    fun connection() {
        val fixture = fixture("connection.json")
        fixture.getValue("states").jsonArray.map { it.str } shouldBe YorinServerRules.State.entries.map { it.code }
        fixture.getValue("probes").jsonObject.keys shouldBe setOf("cloudstream", "suwayomi", "mihon")
        val cases = fixture.cases()
        cases.size shouldBe 25
        cases.forEach { case ->
            val saved = case.getValue("saved").jsonObject
            val info = answer(case.getValue("info"))!!
            val probe = answer(case["probe"])
            val state = YorinServerRules.state(
                savedRemoteId = saved["remoteId"].strOrNull,
                hasToken = saved.getValue("hasToken").jsonPrimitive.boolean,
                info = info,
                probe = probe,
            )
            val read = info.takeIf { it.status == 200 }?.let { YorinServerRules.parseInfo(it.body) as? ServerInfo.Read }
            val probed = probe != null
            withClue(case.name()) {
                buildJsonObject {
                    put("state", state.code)
                    put("messageKey", state.messageKey)
                    put("paused", state.paused)
                    put("probeEngine", if (probed) read?.let(YorinServerRules::probeEngine) else null)
                    put(
                        "readyEngines",
                        JsonArray(
                            if (state == YorinServerRules.State.CONNECTED) {
                                YorinServerRules.readyEngines(read!!).map(::JsonPrimitive)
                            } else {
                                emptyList()
                            },
                        ),
                    )
                } shouldBe case.getValue("expect")
            }
        }
    }

    @Test
    fun `repository links`() {
        val fixture = fixture("repo-links.json")
        val links = fixture.cases("links")
        links.size shouldBe 13
        links.forEach { case ->
            val got = YorinServerRules.classifyLink(case.getValue("input").str)
            withClue(case.name()) {
                buildJsonObject {
                    put("kind", got.kind.code)
                    put("repoUrl", got.repoUrl)
                } shouldBe case.getValue("expect")
            }
        }
        val bodies = fixture.cases("bodies")
        bodies.size shouldBe 14
        bodies.forEach { case ->
            val (kind, listUrl) = YorinServerRules.classifyBody(
                case.getValue("url").str,
                case.getValue("body").str,
                case["pluginList"].strOrNull,
            )
            withClue(case.name()) {
                buildJsonObject {
                    put("kind", kind.code)
                    if (listUrl != null) put("pluginListUrl", listUrl)
                } shouldBe case.getValue("expect")
            }
        }
    }
}
