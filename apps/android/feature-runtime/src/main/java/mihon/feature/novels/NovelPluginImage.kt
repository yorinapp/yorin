package mihon.feature.novels

import coil3.ImageLoader
import coil3.decode.DataSource
import coil3.decode.ImageSource
import coil3.fetch.FetchResult
import coil3.fetch.Fetcher
import coil3.fetch.SourceFetchResult
import coil3.key.Keyer
import coil3.request.Options
import mihon.feature.novels.runtime.NovelGuardedHttp
import okhttp3.Headers
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.OkHttpClient
import java.io.IOException
import java.util.concurrent.TimeUnit

/**
 * An image a plugin site hosts (a cover). It loads through the network guard, never to a loopback, private or local
 * address, with every redirect checked, unlike the shared loader's plain http(s) fetch.
 */
data class NovelPluginImage(val url: String) {

    companion object {
        /** A plugin's image for [url]; a file path, or nothing, stays as it is. */
        fun of(url: String?): Any? {
            val trimmed = url?.trim()?.takeIf { it.isNotEmpty() } ?: return null
            return if (trimmed.startsWith("http://", true) || trimmed.startsWith("https://", true)) {
                NovelPluginImage(trimmed)
            } else {
                trimmed
            }
        }
    }
}

class NovelPluginImageFetcher(
    private val image: NovelPluginImage,
    private val options: Options,
    private val client: OkHttpClient,
) : Fetcher {

    override suspend fun fetch(): FetchResult {
        val url = image.url.toHttpUrlOrNull() ?: throw IOException("invalid URL")
        val response = NovelGuardedHttp.get(client, url, MAX_REDIRECTS) { _, _ -> Headers.Builder().build() }
        val body = response.body
        if (!response.isSuccessful) {
            response.close()
            throw IOException("HTTP ${response.code}")
        }
        return SourceFetchResult(
            source = ImageSource(source = body.source(), fileSystem = options.fileSystem),
            mimeType = body.contentType()?.toString(),
            dataSource = DataSource.NETWORK,
        )
    }

    class Factory(private val client: Lazy<OkHttpClient>) : Fetcher.Factory<NovelPluginImage> {
        private val guarded by lazy {
            NovelGuardedHttp.client(
                client.value,
            ).newBuilder().callTimeout(IMAGE_TIMEOUT_SECONDS, TimeUnit.SECONDS).build()
        }

        override fun create(data: NovelPluginImage, options: Options, imageLoader: ImageLoader): Fetcher =
            NovelPluginImageFetcher(data, options, guarded)
    }

    class ImageKeyer : Keyer<NovelPluginImage> {
        override fun key(data: NovelPluginImage, options: Options): String = data.url
    }

    private companion object {
        const val MAX_REDIRECTS = 5
        const val IMAGE_TIMEOUT_SECONDS = 15L
    }
}
