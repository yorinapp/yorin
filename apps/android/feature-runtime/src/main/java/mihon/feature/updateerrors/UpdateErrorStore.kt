package mihon.feature.updateerrors

import android.content.Context
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.serialization.json.Json
import java.io.File

/**
 * The titles that failed in the last library update of each kind (manga, media, novels), kept in a small JSON file
 * so they survive a restart. A run replaces the failures of its kind when it starts and records its own when it ends.
 */
@SingleIn(AppScope::class)
class UpdateErrorStore internal constructor(private val file: File, private val json: Json) {

    @Inject
    constructor(context: Context, json: Json) : this(File(context.filesDir, FILE_NAME), json)

    private val flow = MutableStateFlow(read())
    val log: StateFlow<UpdateErrorLog> = flow.asStateFlow()

    /** A full run of [kind] starts: its earlier failures are cleared. */
    fun begin(kind: UpdateErrorKind) = change { it.copy(errors = it.errors.filterNot { error -> error.kind == kind }) }

    /**
     * The run of [kind] ended at [now] with [failed]. A retry of some titles passes them as [retried]: their earlier
     * failures give way to the new ones.
     */
    fun finish(kind: UpdateErrorKind, failed: List<UpdateError>, now: Long, retried: Set<Long>? = null) = change {
        val kept = if (retried == null) it.errors else it.errors.filterNot { e -> e.kind == kind && e.id in retried }
        it.copy(errors = kept + failed, finishedAt = it.finishedAt + (kind to now))
    }

    /** A title was updated or left the library: it is no longer an error. */
    fun resolve(kind: UpdateErrorKind, id: Long) = change {
        it.copy(errors = it.errors.filterNot { error -> error.kind == kind && error.id == id })
    }

    private fun change(transform: (UpdateErrorLog) -> UpdateErrorLog) {
        synchronized(this) {
            flow.update(transform)
            write(flow.value)
        }
    }

    private fun read(): UpdateErrorLog = try {
        if (file.isFile) json.decodeFromString(UpdateErrorLog.serializer(), file.readText()) else UpdateErrorLog()
    } catch (_: Exception) {
        UpdateErrorLog()
    }

    private fun write(log: UpdateErrorLog) {
        try {
            file.parentFile?.mkdirs()
            val temp = File(file.parentFile, "$FILE_NAME.tmp")
            temp.writeText(json.encodeToString(UpdateErrorLog.serializer(), log))
            if (!temp.renameTo(file)) file.writeText(temp.readText())
        } catch (_: Exception) {
            // The list is a convenience: a full disk must not fail the update that produced it.
        }
    }

    private companion object {
        const val FILE_NAME = "update_errors.json"
    }
}
