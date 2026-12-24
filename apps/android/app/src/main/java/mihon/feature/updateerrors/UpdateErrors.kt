package mihon.feature.updateerrors

import eu.kanade.tachiyomi.network.HttpException
import kotlinx.serialization.Serializable
import tachiyomi.domain.chapter.model.NoChaptersException
import tachiyomi.domain.source.model.SourceNotInstalledException
import java.io.IOException
import java.net.SocketTimeoutException

/** The library a failed title belongs to; each has its own update run. */
enum class UpdateErrorKind { MANGA, MEDIA, NOVEL }

/** Why a title couldn't update, in the words of the "Update errors" screen. */
enum class UpdateErrorReason {
    SOURCE_UNRESPONSIVE,
    NETWORK,
    NOT_FOUND,
    SOURCE_MISSING,
    OTHER,
    ;

    companion object {
        /** The reason for [error], looking through its causes. */
        fun of(error: Throwable): UpdateErrorReason {
            val chain = generateSequence(error) { it.cause?.takeIf { cause -> cause !== it } }.take(8).toList()
            chain.forEach { e ->
                when {
                    e is SourceNotInstalledException -> return SOURCE_MISSING
                    e is NoChaptersException -> return NOT_FOUND
                    e is HttpException && (e.code == 404 || e.code == 410) -> return NOT_FOUND
                    e is HttpException && e.code >= 500 -> return SOURCE_UNRESPONSIVE
                    e is SocketTimeoutException -> return SOURCE_UNRESPONSIVE
                }
            }
            return if (chain.any { it is IOException }) NETWORK else OTHER
        }
    }
}

@Serializable
data class UpdateError(
    val kind: UpdateErrorKind,
    val id: Long,
    val title: String,
    /** The source's id, for the cover of a manga and the migrate flow. */
    val sourceId: Long,
    val sourceName: String,
    val reason: UpdateErrorReason,
    /** The error's own text, shown for [UpdateErrorReason.OTHER]. */
    val message: String? = null,
    /** The title's cover: a URL for anime and shows and manga, the stored cover for a novel. */
    val coverUrl: String? = null,
)

/** The failures of the last run of each library and when each run ended (ms). */
@Serializable
data class UpdateErrorLog(
    val errors: List<UpdateError> = emptyList(),
    val finishedAt: Map<UpdateErrorKind, Long> = emptyMap(),
) {
    /** When the latest of the runs ended, 0 when none did. */
    val lastUpdate: Long get() = finishedAt.values.maxOrNull() ?: 0
}
