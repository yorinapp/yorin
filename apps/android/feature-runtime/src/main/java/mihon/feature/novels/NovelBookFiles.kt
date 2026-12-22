package mihon.feature.novels

import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import eu.kanade.tachiyomi.network.NetworkHelper
import eu.kanade.tachiyomi.network.interceptor.CloudflareInterceptor
import kotlinx.coroutines.CancellationException
import mihon.feature.novels.runtime.NovelBookFile
import mihon.feature.novels.runtime.NovelBookFileDownloader
import mihon.feature.novels.runtime.NovelBrowser
import mihon.feature.novels.runtime.NovelResolveProgress
import mihon.feature.novels.runtime.NovelSourceManager
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import shiori.domain.novel.model.Novel
import shiori.domain.novel.model.NovelBookPlace

/**
 * A plugin novel's whole-book files (docs/NOVELS_PLAN.md, "Book files"): lists them with the plugin, downloads one
 * natively and imports it as its own `book` entry of the plugin's source, with the url
 * `<novel path>#file:<file url>`, so each file is its own entry and a second download replaces that entry's file.
 */
@Inject
@SingleIn(AppScope::class)
class NovelBookFiles(
    network: NetworkHelper,
    private val files: NovelFiles,
    private val importer: NovelImporter,
    private val manager: NovelSourceManager,
    private val browser: NovelBrowser,
    private val placement: NovelBookPlacement,
) {
    /**
     * A finished download: the imported book, and whether it took the novel's place (a files-only entry left the
     * library for it; the title page then opens the book in the entry's place, docs/NOVELS_PLAN.md "Import").
     */
    class Downloaded(val imported: NovelImporter.Imported, val replaced: Boolean) {
        val novelId: Long get() = imported.novelId
    }

    private val downloader = NovelBookFileDownloader(
        // The Cloudflare solver must never answer for a plugin: a check goes back to the user.
        network.client.newBuilder().apply { interceptors().removeAll { it is CloudflareInterceptor } }.build(),
        files.books,
        browser = browser,
    ).also { it.deleteStale() }

    suspend fun list(novel: Novel): List<NovelBookFile> = manager.plugin(novel.sourceId).bookFiles(novel.url)

    /**
     * Downloads [entry] for [novel] and imports it; [onProgress] gets the bytes and the total when known, [onPhase] what
     * the plugin's `resolveBookFile` reports meanwhile. [site] is the declared (or effective) site; the one used for
     * the Referer and cookie scope is [NovelEffectiveSite] of it, the novel's, the candidate's and the file's address.
     */
    suspend fun import(
        novel: Novel,
        site: String,
        entry: NovelBookFile,
        onProgress: (bytes: Long, total: Long?) -> Unit,
        onPhase: (NovelResolveProgress) -> Unit = {},
    ): Downloaded {
        val resolved = resolve(novel, entry, onPhase)
        val effective = NovelEffectiveSite.of(
            site,
            listOf(novel.url, entry.url, resolved.url),
            manager.requestedHosts(novel.sourceId),
        )
        onPhase(NovelResolveProgress(phase = "downloading"))
        val downloaded = downloader.download(resolved, effective, onProgress)
        val temp = downloaded.file
        val imported = try {
            importer.import(
                temp,
                BookOrigin(
                    sourceId = novel.sourceId,
                    url = identity(novel.url, entry.url),
                    format = downloaded.format,
                    description = novel.description,
                    coverUrl = novel.coverUrl,
                    author = novel.author,
                    preferFile = true,
                ),
                fallbackTitle = novel.title,
            )
        } finally {
            temp.delete()
        }
        val navigate = placement.afterDownload(novel.id, imported.novelId)
        return Downloaded(imported, replaced = navigate == NovelBookPlace.Navigate.REPLACE)
    }

    /**
     * The hidden web view tries the check at [url] (the address that showed it); when the site's own script passes it,
     * the plugin learns the web view's User-Agent and the host's solved mark, so a check page that shows again enters
     * browser mode. False when it did not pass by itself or there is no web view.
     */
    suspend fun passCheckHidden(novel: Novel, url: String): Boolean {
        val transport = browser.transport
        val host = url.toHttpUrlOrNull()?.host ?: return false
        val passed = try {
            transport.passesByItself(url)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            false
        }
        if (passed) runCatching { manager.plugin(novel.sourceId).challengePassed(host, transport.userAgent) }
        return passed
    }

    /**
     * The plugin's `resolveBookFile` for [entry], asked right before each download and never cached. A browser check
     * on its pages is thrown as it is, so the download flow can confirm it and restart.
     */
    private suspend fun resolve(
        novel: Novel,
        entry: NovelBookFile,
        onPhase: (NovelResolveProgress) -> Unit,
    ): NovelBookFile {
        val plugin = manager.plugin(novel.sourceId)
        if (!plugin.description.resolveBookFile) return entry
        onPhase(NovelResolveProgress(phase = "preparing"))
        return plugin.resolveBookFile(entry, novel.url, onPhase).let { it.copy(format = it.format ?: entry.format) }
    }

    companion object {
        /** `<novel path>#file:<normalised file url>`. */
        fun identity(novelPath: String, fileUrl: String): String = "$novelPath#file:$fileUrl"
    }
}
