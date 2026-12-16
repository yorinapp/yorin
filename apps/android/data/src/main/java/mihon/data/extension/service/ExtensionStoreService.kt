package mihon.data.extension.service

import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import eu.kanade.tachiyomi.extension.model.Extension
import eu.kanade.tachiyomi.network.GET
import eu.kanade.tachiyomi.network.NetworkHelper
import eu.kanade.tachiyomi.network.await
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.protobuf.ProtoBuf
import logcat.LogPriority
import mihon.data.extension.host.ExtensionIndex
import mihon.data.extension.host.RepoRedirects
import mihon.domain.extension.model.ExtensionStore
import tachiyomi.core.common.util.system.logcat
import kotlin.coroutines.cancellation.CancellationException

@Inject
@SingleIn(AppScope::class)
class ExtensionStoreService(
    private val network: NetworkHelper,
    private val json: Json,
    private val protoBuf: ProtoBuf,
) {
    suspend fun fetch(indexUrl: String): Result<ExtensionStore> = withContext(Dispatchers.IO) {
        try {
            Result.success(ExtensionIndex.resolveStore(json, protoBuf, indexUrl, ::get).store)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            logcat(LogPriority.ERROR, e) { "Failed to add extension store '$indexUrl'" }
            Result.failure(e)
        }
    }

    suspend fun getExtensions(store: ExtensionStore): Result<List<Extension.Available>> = withContext(Dispatchers.IO) {
        try {
            Result.success(ExtensionIndex.extensions(json, protoBuf, store, ::get))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Result.failure(e)
        }
    }

    // Repository redirects follow RepoRedirects (at most 5, never https to http), so OkHttp's own are off
    private val client by lazy { network.client.newBuilder().followRedirects(false).followSslRedirects(false).build() }

    private suspend fun get(url: String): RepoRedirects.Answer = client.newCall(GET(url)).await().use { response ->
        RepoRedirects.Answer(
            status = response.code,
            location = response.header("Location"),
            body = if (response.isSuccessful) response.body.bytes() else ByteArray(0),
        )
    }
}
