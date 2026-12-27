package mihon.feature.novels

import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import kotlinx.coroutines.CancellationException
import logcat.LogPriority
import shiori.domain.novel.model.NovelBookPlace
import shiori.domain.novel.repository.NovelBookPlaceRepository
import tachiyomi.core.common.util.system.logcat

/**
 * The book takes the page's place (docs/NOVELS_PLAN.md, "Book files" > "Import"): after a download, and once at
 * startup for books downloaded before this existed. The rules are [NovelBookPlace].
 */
@Inject
@SingleIn(AppScope::class)
class NovelBookPlacement(
    private val repository: NovelBookPlaceRepository,
    private val preferences: NovelPreferences,
) {
    /** After [bookId] was downloaded from [webId]'s page: the book is in the library and may take the entry's place. */
    suspend fun afterDownload(webId: Long, bookId: Long): NovelBookPlace.Navigate =
        repository.afterDownload(webId, bookId)

    /** The one-time startup pass; the flag is set only after it worked, so a failure is tried again next start. */
    suspend fun cleanupOnce() {
        if (preferences.bookPlaceDone.get()) return
        try {
            repository.cleanup()
            preferences.bookPlaceDone.set(true)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            logcat(LogPriority.WARN, e) { "Novels: the book place pass failed" }
        }
    }
}
