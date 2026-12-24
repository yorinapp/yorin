package mihon.feature.updateerrors

import android.content.Context
import eu.kanade.tachiyomi.data.library.LibraryUpdateWorker
import eu.kanade.tachiyomi.util.system.workManager
import mihon.feature.media.update.MediaUpdateJob
import mihon.feature.novels.update.NovelUpdateJob

/** Updates just the titles that failed, each library through its own update job. */
object UpdateErrorRetry {

    fun retry(context: Context, errors: List<UpdateError>) {
        errors.groupBy { it.kind }.forEach { (kind, list) ->
            val ids = list.map { it.id }.toLongArray()
            when (kind) {
                UpdateErrorKind.MANGA -> LibraryUpdateWorker.retry(context.workManager, ids)
                UpdateErrorKind.MEDIA -> MediaUpdateJob.retry(context, ids)
                UpdateErrorKind.NOVEL -> NovelUpdateJob.retry(context, ids)
            }
        }
    }
}
