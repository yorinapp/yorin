package mihon.domain.source.health

/** What a source request was for, so the Source health screen can say where it went wrong. */
enum class SourceOperation {
    LibraryUpdate,
    Browse,
    Details,
    Pages,
    HealthCheck,
}

/** Keeps each source's recent request outcomes for the Source health screen. */
interface SourceHealthRecorder {
    /** Records a request to [sourceId]: a success when [error] is null. */
    fun record(sourceId: Long, operation: SourceOperation, error: Throwable? = null)
}

/** Runs a request to [sourceId] and records how it went. */
inline fun <T> SourceHealthRecorder.recording(
    sourceId: Long,
    operation: SourceOperation,
    block: () -> T,
): T {
    val result = try {
        block()
    } catch (e: LinkageError) {
        // An extension built for a newer API than the app offers: an ordinary failure, not a crash
        val error = ExtensionNeedsNewerApp(e)
        record(sourceId, operation, error)
        throw error
    } catch (e: Throwable) {
        record(sourceId, operation, e)
        throw e
    }
    record(sourceId, operation)
    return result
}

/** A source's extension calls API this app doesn't have (NoSuchMethodError and its kin). */
class ExtensionNeedsNewerApp(cause: LinkageError) :
    Exception(
        "This extension needs a newer Yorin (${cause::class.simpleName}: ${cause.message.orEmpty().take(120)})",
        cause,
    )
