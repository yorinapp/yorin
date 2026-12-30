package app.yorin.yorin_extensions.aidoku

import android.app.Application
import android.os.Handler
import android.os.Looper
import app.yorin.yorin_extensions.host.HostServices
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import java.util.concurrent.ExecutorService
import java.util.concurrent.RejectedExecutionException

/**
 * Aidoku sources on Android behind the channel `yorin/aix` (the contract of packages/yorin_aix/README.md, which the iOS
 * plugin answers with MangaKit): method `call` with `{method, json}`, answered by a JSON string `{"result": …}` or
 * `{"error": {"code", "message"}}`. An install reports its download as `progress` calls to Dart, `{id, fraction}` for
 * the `progressId` in its arguments. The calls are [AidokuService]'s.
 */
class AidokuChannel(
    private val application: Application,
    messenger: BinaryMessenger,
    private val executor: ExecutorService,
) : MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, "yorin/aix").also { it.setMethodCallHandler(this) }
    private val main = Handler(Looper.getMainLooper())
    private val service by lazy { AidokuService(application, HostServices.install(application)) }

    fun detach() {
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "call") return result.notImplemented()
        val method = call.argument<String>("method") ?: return result.error("badRequest", "missing method", null)
        val json = call.argument<String>("json").orEmpty()
        try {
            executor.execute {
                val answer = answer(method, json)
                main.post { result.success(answer) }
            }
        } catch (_: RejectedExecutionException) {
            result.success(error("failed", "the Aidoku host is shutting down"))
        }
    }

    private fun answer(method: String, json: String): String = try {
        val args = Json.parseToJsonElement(json.ifEmpty { "{}" }) as? JsonObject ?: JsonObject(emptyMap())
        val result = service.call(method, args) { id, fraction ->
            main.post { channel.invokeMethod("progress", mapOf("id" to id, "fraction" to fraction)) }
        }
        buildJsonObject { put("result", result) }.toString()
    } catch (e: AixFailure) {
        error(e.code, e.message.orEmpty())
    } catch (e: Throwable) {
        error("failed", e.message ?: e.toString())
    }

    private fun error(code: String, message: String): String = buildJsonObject {
        put(
            "error",
            buildJsonObject {
                put("code", code)
                put("message", message)
            },
        )
    }.toString()
}
