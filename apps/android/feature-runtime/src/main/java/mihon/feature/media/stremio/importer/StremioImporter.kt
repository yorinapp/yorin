package mihon.feature.media.stremio.importer

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonObject
import mihon.feature.media.stremio.StremioAddonManager

/**
 * Settings › Tracking › Import from Stremio (`docs/stremio-import.md`): link code, read the library once, preview,
 * import in the background, result. Read-only on Stremio's side; merging never loses anything
 * ([StremioImportRules.merge]).
 */
class StremioImporter(
    val account: StremioAccount,
    private val api: () -> StremioAccountApi,
    private val writer: (StremioImportRules.Options) -> StremioImportWriter,
    private val addons: StremioAddonManager,
    private val scope: CoroutineScope,
) {
    enum class FailureKind { SESSION_ENDED, CODE_EXPIRED, OFFLINE, UNREACHABLE, API }

    data class Failure(val kind: FailureKind, val message: String? = null)

    sealed interface Phase {
        data object Idle : Phase

        /** Showing the code until the user confirms on stremio.com. */
        data class Linking(val link: StremioLinkCode) : Phase
        data object Loading : Phase
        data object Preview : Phase
        data class Importing(val done: Int, val total: Int, val current: String) : Phase
        data object Finished : Phase
        data class Failed(val failure: Failure) : Phase {
            val signInAgain: Boolean get() = failure.kind == FailureKind.SESSION_ENDED
        }
    }

    data class Preview(
        val email: String = "",
        val movies: Int = 0,
        val shows: Int = 0,
        val anime: Int = 0,
        val inProgress: Int = 0,
        val episodesWatched: Int = 0,
        val cantPlace: Int = 0,
        val libraryCount: Int = 0,
        val addons: Int = 0,
    )

    data class Choices(val library: Boolean = true, val progress: Boolean = true, val addons: Boolean = true)

    private val _phase = MutableStateFlow<Phase>(Phase.Idle)
    val phase: StateFlow<Phase> = _phase.asStateFlow()

    private val _preview = MutableStateFlow(Preview())
    val preview: StateFlow<Preview> = _preview.asStateFlow()

    private val _result = MutableStateFlow(StremioImportResult())
    val result: StateFlow<StremioImportResult> = _result.asStateFlow()

    private val _choices = MutableStateFlow(Choices())
    val choices: StateFlow<Choices> = _choices.asStateFlow()

    private var fetched: List<StremioFetchedItem> = emptyList()
    private var collection: JsonObject? = null
    private var job: Job? = null

    val isImporting: Boolean get() = _phase.value is Phase.Importing

    fun setChoices(update: (Choices) -> Choices) = _choices.update(update)

    /** The settings row: sign in when there is no session, else read the library again. */
    fun begin() {
        if (isImporting) return
        job?.cancel()
        if (account.authKey != null) loadPreview() else startLinking()
    }

    fun startLinking() {
        job?.cancel()
        val api = api()
        job = scope.launch {
            try {
                val link = api.createLink()
                _phase.value = Phase.Linking(link)
                val key = StremioLinking.waitForKey(api, link.code)
                val email = runCatching { api.email(key) }.getOrDefault("")
                account.connect(key, email)
                _phase.value = Phase.Loading
                read(api, key, email)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                fail(e)
            }
        }
    }

    fun loadPreview() {
        val key = account.authKey ?: return startLinking()
        job?.cancel()
        _phase.value = Phase.Loading
        val api = api()
        job = scope.launch {
            try {
                var email = account.email.value.orEmpty()
                if (email.isEmpty()) email = runCatching { api.email(key) }.getOrDefault("")
                read(api, key, email)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                fail(e)
            }
        }
    }

    private suspend fun read(api: StremioAccountApi, authKey: String, email: String) {
        val items = api.libraryItems(authKey, account.lastMtime)
        val collection = runCatching { api.addonCollection(authKey) }.getOrNull()
        fetched = items
        this.collection = collection
        val summary = StremioImportRules.Summary(items.map { it.item })
        _preview.value = Preview(
            email = email,
            movies = summary.kinds[StremioImportRules.Kind.MOVIE] ?: 0,
            shows = summary.kinds[StremioImportRules.Kind.SERIES] ?: 0,
            anime = summary.kinds[StremioImportRules.Kind.ANIME] ?: 0,
            inProgress = summary.inProgress,
            episodesWatched = items.sumOf { fetched ->
                fetched.item.entryOrNull?.watchedField?.let(StremioImportRules::watchedCount) ?: 0
            },
            cantPlace = summary.cantPlace,
            libraryCount = summary.library,
            addons = collection?.let { plan(it).add.size } ?: 0,
        )
        _phase.value = Phase.Preview
    }

    private suspend fun plan(collection: JsonObject): StremioImportRules.AddonPlan {
        addons.start()
        val installed = addons.addons.value.orEmpty().map {
            StremioImportRules.InstalledAddon(it.url, it.manifest.id)
        }
        return StremioImportRules.addons(collection, installed)
    }

    /** Stops what is running; an import in progress ends with what it has done so far. */
    fun cancel() {
        job?.cancel()
        job = null
        if (_phase.value is Phase.Importing) _phase.value = Phase.Finished else _phase.value = Phase.Idle
    }

    fun reset() {
        job?.cancel()
        job = null
        _phase.value = Phase.Idle
        fetched = emptyList()
        collection = null
    }

    /** Ends the session on Stremio and deletes the key. What was imported stays. */
    fun disconnect() {
        val key = account.authKey
        reset()
        account.forget()
        if (key != null) scope.launch { api().logout(key) }
    }

    /** Try again after a failure: a ended session starts over with a new code. */
    fun retry() {
        if ((_phase.value as? Phase.Failed)?.signInAgain == true) account.forget()
        begin()
    }

    private fun fail(error: Exception) {
        val failure = when (error) {
            is StremioAccountException.SessionEnded -> Failure(FailureKind.SESSION_ENDED)
            is StremioAccountException.CodeExpired -> Failure(FailureKind.CODE_EXPIRED)
            is StremioAccountException.Offline -> Failure(FailureKind.OFFLINE)
            is StremioAccountException.Api -> Failure(FailureKind.API, error.message)
            else -> Failure(FailureKind.UNREACHABLE)
        }
        _phase.value = Phase.Failed(failure)
    }

    fun start() {
        if (_phase.value != Phase.Preview) return
        val items = fetched
        val collection = collection
        val choices = _choices.value
        val options = StremioImportRules.Options(choices.library, choices.progress)
        _result.value = StremioImportResult()
        _phase.value = Phase.Importing(0, items.size, "")
        job = scope.launch { run(items, collection, options, choices.addons) }
    }

    private suspend fun run(
        items: List<StremioFetchedItem>,
        collection: JsonObject?,
        options: StremioImportRules.Options,
        withAddons: Boolean,
    ) {
        val writer = writer(options)
        val counts = StremioImportWriter.Counts()
        var addonsAdded = 0
        var addonsSkipped = 0
        try {
            if (options.library || options.progress) {
                items.forEachIndexed { index, item ->
                    _phase.value = Phase.Importing(index, items.size, item.name.orEmpty())
                    writer.apply(item, counts)
                }
            }
            if (withAddons && collection != null) {
                val plan = plan(collection)
                addonsAdded = writer.install(plan, collection)
                addonsSkipped = plan.skip.size + (plan.add.size - addonsAdded)
            }
            account.imported(
                StremioImportRules.watermark(account.lastMtime, items.mapNotNull { it.mtime }),
            )
        } finally {
            val skipped = items.filter { it.item.isUnplaceable() }.map { it.name ?: "?" } + writer.unmapped
            _result.value = StremioImportResult(
                added = counts.added,
                alreadyThere = counts.alreadyThere,
                episodesWatched = counts.episodesWatched,
                resumePoints = counts.resumePoints,
                addonsAdded = addonsAdded,
                addonsSkipped = addonsSkipped,
                skippedTitles = skipped,
            )
            _phase.value = Phase.Finished
        }
    }

    private fun StremioImportRules.Item.isUnplaceable(): Boolean =
        this is StremioImportRules.Item.Skipped && reason in UNPLACEABLE

    /** Canned states for screenshots of debug builds; nothing is read or written. */
    fun demo(state: String) {
        when (state) {
            "link" -> _phase.value = Phase.Linking(StremioLinkCode("4HO4", "https://link.stremio.com/?code=4HO4"))
            "preview" -> {
                _preview.value = Preview("you@example.com", 128, 46, 12, 9, 1204, 3, 186, 7)
                _phase.value = Phase.Preview
            }
            "importing" -> _phase.value = Phase.Importing(86, 189, "Example Title")
            "result" -> {
                _result.value = StremioImportResult(
                    171,
                    15,
                    1204,
                    9,
                    5,
                    2,
                    listOf("Example Title tt0000001", "Example Title tt0000002", "Example Title tt0000003"),
                )
                _phase.value = Phase.Finished
            }
            "connected" -> account.connect("demo", "you@example.com")
            "failed" -> _phase.value = Phase.Failed(Failure(FailureKind.SESSION_ENDED))
        }
    }

    private companion object {
        val UNPLACEABLE = setOf(
            StremioImportRules.SkipReason.UNKNOWN_ID,
            StremioImportRules.SkipReason.UNSUPPORTED_TYPE,
            StremioImportRules.SkipReason.MALFORMED,
        )
    }
}
