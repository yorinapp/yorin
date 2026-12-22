package mihon.feature.contributors

import android.content.Context
import eu.kanade.tachiyomi.network.awaitSuccess
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.File

/** The list shown: the last good download if there is one, else the copy bundled in the app. */
class ContributorsStore(private val context: Context, private val client: OkHttpClient) {

    private val cache get() = File(context.cacheDir, "contributors.json")

    suspend fun load(): Contributors = withContext(Dispatchers.IO) {
        cache.takeIf { it.exists() }?.let { Contributors.parse(it.readText()) }
            ?: context.assets.open(ASSET).use { Contributors.parse(it.reader().readText()) }
            ?: Contributors(emptyList(), emptyList())
    }

    /** Fetches the public file; null on any failure, and only a file that parses is cached. */
    suspend fun refresh(): Contributors? = withContext(Dispatchers.IO) {
        runCatching {
            val text = client.newCall(Request.Builder().url(URL).build()).awaitSuccess().use { it.body.string() }
            Contributors.parse(text)?.also { cache.writeText(text) }
        }.getOrNull()
    }

    private companion object {
        const val ASSET = "contributors.json"
        const val URL = "https://raw.githubusercontent.com/yorinapp/yorin/main/contracts/contributors.json"
    }
}
