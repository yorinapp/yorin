package mihon.feature.hosts

import androidx.preference.EditTextPreference
import androidx.preference.PreferenceDataStore
import androidx.preference.PreferenceScreen
import app.yorin.sourcehosts.HostedChapter
import app.yorin.sourcehosts.HostedManga
import app.yorin.sourcehosts.HostedMangaPage
import app.yorin.sourcehosts.HostedMangaSource
import app.yorin.sourcehosts.HostedPage
import eu.kanade.tachiyomi.source.ConfigurableSource
import eu.kanade.tachiyomi.source.model.FilterList
import eu.kanade.tachiyomi.source.model.MangasPage
import eu.kanade.tachiyomi.source.model.Page
import eu.kanade.tachiyomi.source.model.SChapter
import eu.kanade.tachiyomi.source.model.SManga
import eu.kanade.tachiyomi.source.model.SMangaUpdate
import eu.kanade.tachiyomi.source.online.HttpSource
import okhttp3.OkHttpClient

/**
 * A [HostedMangaSource] (Kotatsu parsers) as a source of the manga list: the hosted models are Mihon's field for
 * field, so each call is a copy. The source keeps the hosted id (`SourceIds.of`), so backups match across apps.
 */
class HostedCatalogueSource(
    private val hosted: HostedMangaSource,
    private val baseClient: () -> OkHttpClient,
    private val settings: Settings? = null,
) : HttpSource(), ConfigurableSource {

    /** The parser settings the user can change: each [keys] entry is a text value the parser reads by that key. */
    class Settings(val keys: List<String>, val get: (String) -> String?, val set: (String, String?) -> Unit)

    override val id: Long = hosted.info.id
    override val name: String = hosted.info.name
    override val lang: String = hosted.info.lang
    override val baseUrl: String = hosted.info.baseUrl.orEmpty().trimEnd('/')
    override val supportsLatest: Boolean = hosted.info.supportsLatest

    /** The parser fetches its own pages through the context's client; images use the app's. */
    override val client: OkHttpClient get() = baseClient()

    override suspend fun getPopularManga(page: Int): MangasPage = hosted.popular(page).toPage()

    override suspend fun getLatestUpdates(page: Int): MangasPage {
        if (!supportsLatest) throw UnsupportedOperationException("Latest updates")
        return hosted.latest(page).toPage()
    }

    override suspend fun getSearchManga(page: Int, query: String, filters: FilterList): MangasPage =
        hosted.search(query, page).toPage()

    override suspend fun getMangaUpdate(
        manga: SManga,
        chapters: List<SChapter>,
        fetchDetails: Boolean,
        fetchChapters: Boolean,
    ): SMangaUpdate {
        var details = HostedManga(url = manga.url, title = manga.title)
        val updated = if (fetchDetails) {
            details = hosted.details(details)
            details.toSManga().also { it.memo = manga.memo }
        } else {
            manga
        }
        val list = if (fetchChapters) hosted.chapters(details).map { it.toSChapter() } else chapters
        return SMangaUpdate(updated, list)
    }

    override suspend fun getPageList(chapter: SChapter): List<Page> =
        hosted.pages(HostedChapter(url = chapter.url, name = chapter.name)).map {
            Page(it.index, it.url, it.imageUrl)
        }

    override suspend fun getImageUrl(page: Page): String = hosted.imageUrl(
        HostedPage(page.index, page.url, page.imageUrl),
    )

    override fun setupPreferenceScreen(screen: PreferenceScreen) {
        val own = settings ?: return
        own.keys.forEach { key ->
            screen.addPreference(
                EditTextPreference(screen.context).apply {
                    this.key = key
                    title = key.replaceFirstChar { it.uppercase() }
                    dialogTitle = title
                    summaryProvider = EditTextPreference.SimpleSummaryProvider.getInstance()
                    isIconSpaceReserved = false
                    preferenceDataStore = object : PreferenceDataStore() {
                        override fun getString(key: String, defValue: String?) = own.get(key) ?: defValue
                        override fun putString(key: String, value: String?) = own.set(key, value)
                    }
                },
            )
        }
    }

    private fun HostedMangaPage.toPage() = MangasPage(mangas.map { it.toSManga() }, hasNextPage)

    private fun HostedManga.toSManga() = SManga.create().also {
        it.url = url
        it.title = title
        it.artist = artist
        it.author = author
        it.description = description
        it.genre = genres.joinToString(", ").ifEmpty { null }
        it.status = status
        it.thumbnail_url = thumbnailUrl
        it.initialized = initialized
    }

    private fun HostedChapter.toSChapter() = SChapter.create().also {
        it.url = url
        it.name = name
        it.date_upload = dateUpload
        it.chapter_number = chapterNumber
        it.scanlator = scanlator
    }
}
