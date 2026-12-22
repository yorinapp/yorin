package mihon.feature.novels.ui

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Assisted
import dev.zacsweers.metro.AssistedFactory
import dev.zacsweers.metro.AssistedInject
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metrox.viewmodel.ManualViewModelAssistedFactory
import dev.zacsweers.metrox.viewmodel.ManualViewModelAssistedFactoryKey
import eu.kanade.tachiyomi.data.track.anime.AnimeSearchResult
import eu.kanade.tachiyomi.data.track.anime.AnimeStatus
import eu.kanade.tachiyomi.data.track.anime.AnimeTrackerErrors
import eu.kanade.tachiyomi.data.track.novel.NovelTrackerApi
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import mihon.core.archive.EpubTocEntry
import mihon.feature.novels.NovelBookCache
import mihon.feature.novels.NovelBookFiles
import mihon.feature.novels.NovelContent
import mihon.feature.novels.NovelDetailLogic
import mihon.feature.novels.NovelDownloadFlow
import mihon.feature.novels.NovelFiles
import mihon.feature.novels.NovelImporter
import mihon.feature.novels.NovelPageState
import mihon.feature.novels.NovelPreferences
import mihon.feature.novels.NovelReadingMath
import mihon.feature.novels.NovelSync
import mihon.feature.novels.details.CatalogDetails
import mihon.feature.novels.details.DetailsView
import mihon.feature.novels.details.NovelDetailsService
import mihon.feature.novels.runtime.NovelBookFile
import mihon.feature.novels.runtime.NovelBookFileException
import mihon.feature.novels.runtime.NovelResolveProgress
import mihon.feature.novels.runtime.NovelRuntimeException
import mihon.feature.novels.runtime.NovelSourceManager
import mihon.feature.novels.tracking.NovelTrackingManager
import mihon.feature.novels.tracking.NovelTrackingRules
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import shiori.domain.novel.model.Novel
import shiori.domain.novel.model.NovelAnnotation
import shiori.domain.novel.model.NovelCategory
import shiori.domain.novel.model.NovelChapter
import shiori.domain.novel.model.NovelIds
import shiori.domain.novel.model.NovelKind
import shiori.domain.novel.model.NovelTrack
import shiori.domain.novel.repository.NovelAnnotationRepository
import shiori.domain.novel.repository.NovelCategoryRepository
import shiori.domain.novel.repository.NovelChapterRepository
import shiori.domain.novel.repository.NovelRepository

@AssistedInject
class NovelDetailViewModel(
    @Assisted private val novelId: Long,
    private val novels: NovelRepository,
    private val chapterRepository: NovelChapterRepository,
    private val categoryRepository: NovelCategoryRepository,
    private val sync: NovelSync,
    private val content: NovelContent,
    private val manager: NovelSourceManager,
    private val preferences: NovelPreferences,
    private val tracking: NovelTrackingManager,
    private val bookFiles: NovelBookFiles,
    private val files: NovelFiles,
    private val importer: NovelImporter,
    private val detailsService: NovelDetailsService,
    private val annotationRepository: NovelAnnotationRepository,
    private val bookCache: NovelBookCache,
) : ViewModel() {

    @AssistedFactory
    @ManualViewModelAssistedFactoryKey
    @ContributesIntoMap(AppScope::class)
    interface Factory : ManualViewModelAssistedFactory {
        fun create(novelId: Long): NovelDetailViewModel
    }

    data class State(
        val loading: Boolean = true,
        val refreshing: Boolean = false,
        val novel: Novel? = null,
        val chapters: List<NovelChapter> = emptyList(),
        val categories: List<NovelCategory> = emptyList(),
        val categoryIds: Set<Long> = emptySet(),
        val error: Throwable? = null,
        val downloading: Set<Long> = emptySet(),
        val site: String = "",
        val wordsPerMinute: Double = 230.0,
        val tracks: List<NovelTrack> = emptyList(),
        /** AniList, MyAnimeList, Hardcover, Novel Updates and NovelList: the ones logged in or already bound. */
        val trackers: List<NovelTrackerApi> = emptyList(),
        /** The tracker whose search dialog is open. */
        val searchFor: NovelTrackerApi? = null,
        /** The plugin offers whole-book files (`describe().bookFiles`). */
        val hasBookFiles: Boolean = false,
        /** The "Download book" sheet, while it is open. */
        val bookFileSheet: BookFileSheet? = null,
        /** A book's file is gone from this device (a restored entry). */
        val fileMissing: Boolean = false,
        /** The catalog details; null while they load. */
        val details: DetailsView? = null,
        /** The "Find details" sheet, while it is open. */
        val matchSheet: MatchSheet? = null,
        /** An EPUB's own table of contents (empty when it has none: the spine stands in). */
        val toc: List<EpubTocEntry> = emptyList(),
        /** Words per spine item (by the item's zip path), for the contents' minutes. */
        val bookWords: Map<String, Int> = emptyMap(),
        val bookmarkCount: Int = 0,
        val highlightCount: Int = 0,
    ) {
        /** What the title page offers (`NovelPageState`): decided by the entry's file and url, never by its kind tag. */
        val page: NovelPageState.State?
            get() = novel?.let { NovelPageState.of(it, hasBookFiles, chapters.size, fileMissing) }

        val isLocal: Boolean get() = page?.isBook == true

        /** The stored format of a book Yorin does not read itself (`mobi`, `fb2`, ...): it opens in another app. */
        val externalFormat: String?
            get() = page?.takeIf { it.primary == NovelPageState.Primary.OPEN_EXTERNAL }?.badge?.lowercase()

        /** Imported from a tracker list and not matched to a plugin yet. */
        val fromTracker: Boolean get() = novel?.sourceId == NovelIds.TRACKER_SOURCE_ID
    }

    /** The "Find details" sheet: the search and its results. */
    data class MatchSheet(
        val query: String,
        val loading: Boolean = true,
        val results: List<CatalogDetails> = emptyList(),
        /** Catalogs that did not answer. */
        val failed: List<String> = emptyList(),
        val error: Boolean = false,
        /** The result being linked. */
        val choosing: String? = null,
    )

    /** The "Download book" sheet: the list, then one file's progress, then its result. */
    data class BookFileSheet(
        val loading: Boolean = true,
        val files: List<NovelBookFile> = emptyList(),
        /** The file being downloaded. */
        val active: NovelBookFile? = null,
        val bytes: Long = 0,
        val total: Long? = null,
        val error: BookFileError? = null,
        /** The imported book's entry, once done. */
        val importedId: Long? = null,
        /**
         * The imported book took this novel's place (a files-only entry left the library for it): the page should
         * open it in the entry's place in the navigation history (docs/NOVELS_PLAN.md, "The book takes the page's
         * place"). Set together with [importedId].
         */
        val replacedBy: Long? = null,
        /** "Download & read": a single file starts at once and the book opens when it is done. */
        val readWhenDone: Boolean = false,
        /** What the plugin's `resolveBookFile` reports while it runs (null once the download itself goes). */
        val progress: NovelResolveProgress? = null,
        /** What the download waits for besides its own progress (a check, a restart). */
        val step: NovelDownloadFlow.Step = NovelDownloadFlow.Step.Running,
        /** The check the user is asked to pass in a window; cleared once the window is opened. */
        val confirmUrl: String? = null,
        /** The file of the last failed attempt: its row's Retry. */
        val retry: NovelBookFile? = null,
    )

    sealed interface BookFileError {
        data class Message(val text: String) : BookFileError
        data class WebPage(val host: String, val status: Int) : BookFileError
        data object Archive : BookFileError
        data object Unknown : BookFileError
        data object TooLarge : BookFileError
        data class Challenge(val url: String?) : BookFileError
    }

    sealed interface Event {
        data class Message(val text: String) : Event
        data class NewChapters(val count: Int) : Event

        /** A chapter download stopped at a browser check: "Pass the check" opens [url]. */
        data class Check(val text: String, val url: String) : Event

        /** A tracker was sent the chapters read. */
        data class TrackUpdated(val trackers: List<String>) : Event

        data class TrackFailed(val tracker: String, val authError: Boolean) : Event
    }

    private val _state = MutableStateFlow(State())
    val state: StateFlow<State> = _state.asStateFlow()

    private val _events = MutableSharedFlow<Event>(extraBufferCapacity = 4)
    val events: SharedFlow<Event> = _events.asSharedFlow()

    private var refreshJob: Job? = null
    private var matchJob: Job? = null

    /** The Details block: the cache when fresh, else the linked entry or an automatic match; stale ones refresh. */
    fun loadDetails(force: Boolean = false) {
        val novel = _state.value.novel ?: return
        if (force || _state.value.details !is DetailsView.Linked) _state.update { it.copy(details = null) }
        viewModelScope.launch {
            val view = detailsService.view(novel, force)
            _state.update { it.copy(details = view) }
            if (view is DetailsView.Linked && view.stale) {
                (detailsService.view(novel, force = true) as? DetailsView.Linked)?.let { fresh ->
                    _state.update { it.copy(details = fresh) }
                }
            }
        }
    }

    fun unlinkDetails() {
        val novel = _state.value.novel ?: return
        viewModelScope.launch {
            detailsService.unlink(novel)
            _state.update { it.copy(details = DetailsView.Unlinked) }
        }
    }

    fun openMatchSheet() {
        val novel = _state.value.novel ?: return
        _state.update { it.copy(matchSheet = MatchSheet(novel.title)) }
        searchMatch(novel.title)
    }

    fun closeMatchSheet() {
        matchJob?.cancel()
        _state.update { it.copy(matchSheet = null) }
    }

    fun searchMatch(text: String) {
        val novel = _state.value.novel ?: return
        matchJob?.cancel()
        _state.update { it.copy(matchSheet = it.matchSheet?.copy(query = text, loading = true, error = false)) }
        matchJob = viewModelScope.launch {
            val found = runCatching { detailsService.search(novel, text) }
            found.exceptionOrNull()?.let { if (it is CancellationException) throw it }
            _state.update {
                it.copy(
                    matchSheet = it.matchSheet?.copy(
                        loading = false,
                        results = found.getOrNull()?.results.orEmpty(),
                        failed = found.getOrNull()?.failed.orEmpty(),
                        error = found.isFailure,
                    ),
                )
            }
        }
    }

    fun chooseMatch(result: CatalogDetails) {
        val novel = _state.value.novel ?: return
        _state.update { it.copy(matchSheet = it.matchSheet?.copy(choosing = result.id)) }
        viewModelScope.launch {
            runCatching { detailsService.choose(novel, result.catalog, result.id) }
                .onSuccess { linked -> _state.update { it.copy(details = linked, matchSheet = null) } }
                .onFailure { e ->
                    if (e is CancellationException) throw e
                    _state.update { it.copy(matchSheet = it.matchSheet?.copy(choosing = null, error = true)) }
                }
        }
    }

    init {
        viewModelScope.launch {
            reload()
            val novel = _state.value.novel
            _state.update { it.copy(loading = false, site = novel?.let(content::siteOf).orEmpty()) }
            loadDetails()
            if (novel != null && NovelIds.hasPlugin(novel)) {
                val offers = runCatching { manager.plugin(novel.sourceId).description.bookFiles }.getOrDefault(false)
                _state.update { it.copy(hasBookFiles = offers) }
            }
            if (novel != null && NovelIds.hasPlugin(novel) &&
                (!novel.initialized || _state.value.chapters.isEmpty())
            ) {
                refresh()
            }
        }
        viewModelScope.launch {
            chapterRepository.getByNovelIdAsFlow(novelId).collect { chapters ->
                _state.update { it.copy(chapters = chapters, wordsPerMinute = preferences.wordsPerMinute) }
                loadToc()
            }
        }
        viewModelScope.launch {
            categoryRepository.getAllAsFlow().collect { categories ->
                _state.update { it.copy(categories = categories) }
            }
        }
    }

    /** Re-reads the novel and its categories; the chapter list follows its own flow. */
    suspend fun reload() {
        val novel = novels.getById(novelId)
        val ids = categoryRepository.getNovelCategoryIds(novelId).toSet()
        val missing = novel != null && NovelIds.isBookEntry(novel) && withContext(Dispatchers.IO) {
            files.bookFile(novel) == null
        }
        _state.update { it.copy(novel = novel, categoryIds = ids, fileMissing = missing) }
        reloadTracks()
        reloadAnnotations()
    }

    private suspend fun reloadAnnotations() {
        val all = runCatching { annotationRepository.getByNovelId(novelId) }.getOrDefault(emptyList())
        _state.update {
            it.copy(
                bookmarkCount = all.count { a -> a.kind == NovelAnnotation.KIND_BOOKMARK },
                highlightCount = all.count { a -> a.kind == NovelAnnotation.KIND_HIGHLIGHT },
            )
        }
    }

    /** An EPUB's table of contents and the words of each spine item, read once from the file. */
    private suspend fun loadToc() {
        val novel = _state.value.novel ?: return
        if (!NovelIds.isBookEntry(novel) || _state.value.fileMissing || _state.value.bookWords.isNotEmpty()) return
        val urls = _state.value.chapters.map { it.url }
        if (urls.isEmpty()) return
        val loaded = withContext(Dispatchers.IO) {
            val book = bookCache.book(novel) ?: return@withContext null
            book.toc to urls.associateWith { url ->
                book.read(url)?.let { NovelReadingMath.wordCount(String(it, Charsets.UTF_8)) } ?: 0
            }
        } ?: return
        _state.update { it.copy(toc = loaded.first, bookWords = loaded.second) }
    }

    private suspend fun reloadTracks() {
        val tracks = tracking.tracks(novelId)
        val kind = _state.value.novel?.kind ?: NovelKind.WEB
        val trackers = NovelTrackingRules.order(
            tracking.all().filter { api -> api.isLoggedIn || tracks.any { it.trackerId == api.trackerId } },
            kind,
        ) { it.trackerId }
        _state.update { it.copy(tracks = tracks, trackers = trackers) }
    }

    fun reloadAsync() {
        viewModelScope.launch { reload() }
    }

    /** parseNovel (and parsePage), merged into the stored novel and its chapters. */
    fun refresh() {
        val novel = _state.value.novel ?: return
        if (!NovelIds.hasPlugin(novel) || refreshJob?.isActive == true) return
        refreshJob = viewModelScope.launch {
            _state.update { it.copy(refreshing = true, error = null) }
            try {
                val added = sync.refresh(novel)
                reload()
                if (added > 0) _events.tryEmit(Event.NewChapters(added))
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _state.update { it.copy(error = e) }
            } finally {
                _state.update { it.copy(refreshing = false) }
            }
        }
    }

    fun challengePassed(host: String, userAgent: String?) {
        val novel = _state.value.novel ?: return
        viewModelScope.launch { runCatching { manager.plugin(novel.sourceId).challengePassed(host, userAgent) } }
    }

    fun setFavorite(favorite: Boolean) {
        viewModelScope.launch {
            novels.setFavorite(novelId, favorite, _state.value.categoryIds.toList())
            reload()
        }
    }

    fun toggleCategory(category: NovelCategory) {
        viewModelScope.launch {
            val ids = _state.value.categoryIds.let { if (category.id in it) it - category.id else it + category.id }
            if (_state.value.novel?.favorite == true) {
                categoryRepository.setNovelCategories(novelId, ids.toList())
            } else {
                novels.setFavorite(novelId, true, ids.toList())
            }
            reload()
        }
    }

    fun createCategory(name: String) {
        val trimmed = name.trim()
        if (trimmed.isEmpty()) return
        viewModelScope.launch {
            val id = categoryRepository.create(trimmed)
            categoryRepository.getAll().firstOrNull { it.id == id }?.let { toggleCategory(it) }
        }
    }

    /** A book whose file is gone: the same file picked again fills the entry back in (matched by its hash). */
    fun importAgain(uri: android.net.Uri) {
        viewModelScope.launch {
            try {
                val result = importer.import(uri)
                if (result.novelId != novelId) _events.tryEmit(Event.Message(result.title))
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _events.tryEmit(Event.Message(e.message.orEmpty()))
            }
            reload()
        }
    }

    fun setKind(kind: NovelKind) {
        val novel = _state.value.novel ?: return
        viewModelScope.launch {
            novels.save(novel.copy(kind = kind))
            reload()
        }
    }

    /** The novel's own page on its site (the plugin's `resolveUrl` with `isNovel`), null when it cannot say. */
    suspend fun novelPageUrl(): String? {
        val novel = _state.value.novel ?: return null
        if (!NovelIds.hasPlugin(novel)) return null
        return runCatching { manager.plugin(novel.sourceId).resolveUrl(novel.url, isNovel = true) }
            .getOrNull()?.takeIf { it.isNotBlank() }
    }

    fun setRead(ids: List<Long>, read: Boolean) {
        viewModelScope.launch {
            chapterRepository.setRead(ids, read)
            if (read) report(tracking.chaptersRead(novelId, _state.value.chapters.filter { it.id in ids }))
        }
    }

    private fun report(results: List<NovelTrackingManager.PushResult>) {
        results.filterNot { it.ok }.forEach { _events.tryEmit(Event.TrackFailed(it.tracker, it.authError)) }
        results.filter { it.ok }.map { it.tracker }.takeIf { it.isNotEmpty() }
            ?.let { _events.tryEmit(Event.TrackUpdated(it)) }
        viewModelScope.launch { reloadTracks() }
    }

    /** Opens the tracker's search for this novel. */
    fun trackWith(trackerId: Long) {
        _state.update { it.copy(searchFor = tracking.api(trackerId)) }
    }

    fun closeSearch() {
        _state.update { it.copy(searchFor = null) }
    }

    suspend fun searchTracker(query: String): List<AnimeSearchResult> =
        _state.value.searchFor?.let { tracking.search(it, query) }.orEmpty()

    fun pickSearchResult(result: AnimeSearchResult) {
        val api = _state.value.searchFor ?: return
        val novel = _state.value.novel ?: return
        _state.update { it.copy(searchFor = null) }
        viewModelScope.launch {
            try {
                tracking.bind(novel, api, result)
                reloadTracks()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _events.tryEmit(Event.TrackFailed(api.name, AnimeTrackerErrors.isAuth(e)))
            }
        }
    }

    fun setTrackStatus(track: NovelTrack, status: AnimeStatus) =
        edit { tracking.setStatus(track, status) }

    fun setTrackProgress(track: NovelTrack, chapter: Int) =
        edit { tracking.setProgress(track, chapter) }

    /** A 1–10 score for every tracker the novel is bound to; null clears it. */
    fun setTrackScore(score: Int?) {
        viewModelScope.launch {
            _state.value.tracks.map { tracking.setScore(it, score) }.let(::report)
        }
    }

    fun retryTrack(track: NovelTrack) = edit { tracking.retry(track) }

    fun removeTrack(track: NovelTrack, alsoRemote: Boolean) {
        viewModelScope.launch {
            tracking.unbind(track, alsoRemote)?.takeIf { !it.ok }
                ?.let { _events.tryEmit(Event.TrackFailed(it.tracker, it.authError)) }
            reloadTracks()
        }
    }

    private fun edit(block: suspend () -> NovelTrackingManager.PushResult) {
        viewModelScope.launch { report(listOf(block())) }
    }

    fun setBookmark(ids: List<Long>, bookmark: Boolean) {
        viewModelScope.launch { chapterRepository.setBookmark(ids, bookmark) }
    }

    fun markPreviousRead(chapter: NovelChapter) {
        setRead(NovelDetailLogic.previousIds(_state.value.chapters, chapter), true)
    }

    fun download(targets: List<NovelChapter>) {
        val novel = _state.value.novel ?: return
        if (_state.value.isLocal) return
        viewModelScope.launch {
            for (chapter in targets) {
                if (chapter.downloaded || chapter.id in _state.value.downloading) continue
                _state.update { it.copy(downloading = it.downloading + chapter.id) }
                try {
                    content.download(novel, chapter)
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    val text = "${chapter.name}: ${e.message.orEmpty()}"
                    val check = (e as? NovelRuntimeException.Challenge)
                        ?.let { it.url ?: _state.value.site }?.takeIf { it.isNotBlank() }
                    _events.tryEmit(if (check != null) Event.Check(text, check) else Event.Message(text))
                } finally {
                    _state.update { it.copy(downloading = it.downloading - chapter.id) }
                }
            }
        }
    }

    fun removeDownloads(targets: List<NovelChapter>) {
        viewModelScope.launch {
            targets.filter { it.downloaded }.forEach { content.removeDownload(novelId, it.id) }
        }
    }

    private var bookFileJob: Job? = null

    /**
     * Opens the sheet and asks the plugin for the novel's files, once per opening: a call while the sheet is open
     * (a refresh, a second tap) changes nothing. With [readWhenDone] a single file starts at once.
     */
    fun openBookFiles(readWhenDone: Boolean = false) {
        val novel = _state.value.novel ?: return
        if (_state.value.bookFileSheet != null) return
        _state.update { it.copy(bookFileSheet = BookFileSheet(readWhenDone = readWhenDone)) }
        loadBookFiles(novel, readWhenDone)
    }

    /** Asks the plugin for the files again (a passed check, Try again). */
    fun reloadBookFiles() {
        val novel = _state.value.novel ?: return
        val sheet = _state.value.bookFileSheet ?: return
        if (sheet.active != null) return
        updateSheet { it.copy(loading = true, files = emptyList(), error = null) }
        loadBookFiles(novel, sheet.readWhenDone)
    }

    private fun loadBookFiles(novel: Novel, readWhenDone: Boolean) {
        bookFileJob?.cancel()
        bookFileJob = viewModelScope.launch {
            try {
                val files = bookFiles.list(novel)
                updateSheet { it.copy(loading = false, files = files) }
                files.singleOrNull()?.takeIf { readWhenDone }?.let { runDownload(novel, it) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                updateSheet { it.copy(loading = false, error = errorOf(e)) }
            }
        }
    }

    /** Downloads [file] and imports it as its own book entry. */
    fun downloadBookFile(file: NovelBookFile) {
        val novel = _state.value.novel ?: return
        if (_state.value.bookFileSheet?.active != null || downloadFlow != null) return
        bookFileJob?.cancel()
        bookFileJob = viewModelScope.launch { runDownload(novel, file) }
    }

    private var downloadFlow: NovelDownloadFlow<NovelBookFiles.Downloaded>? = null
    private var visibleCheck: CompletableDeferred<Boolean>? = null

    /**
     * One press of Download: the row stays through a browser check (hidden check, then the visible window at the failed
     * address, then the same download again; at most one of each), and ends as the book or a failure with Retry.
     */
    private suspend fun runDownload(novel: Novel, file: NovelBookFile) {
        updateSheet {
            it.copy(
                active = file,
                bytes = 0,
                total = file.size,
                error = null,
                retry = null,
                progress = null,
                step = NovelDownloadFlow.Step.Running,
            )
        }
        val flow = NovelDownloadFlow(
            object : NovelDownloadFlow.Deps<NovelBookFiles.Downloaded> {
                override suspend fun run() = bookFiles.import(
                    novel,
                    _state.value.site,
                    file,
                    onProgress = { bytes, total ->
                        updateSheet {
                            it.copy(bytes = bytes, total = total ?: it.total, step = NovelDownloadFlow.Step.Running)
                        }
                    },
                    onPhase = { phase ->
                        updateSheet {
                            it.copy(
                                progress = phase.takeIf { p -> p.phase != "downloading" },
                                step = NovelDownloadFlow.Step.Running,
                            )
                        }
                    },
                )

                override suspend fun hiddenCheck(url: String) = bookFiles.passCheckHidden(novel, url)

                override suspend fun visibleCheck(url: String): Boolean {
                    val answer = CompletableDeferred<Boolean>()
                    visibleCheck = answer
                    updateSheet { it.copy(confirmUrl = url) }
                    try {
                        return answer.await()
                    } finally {
                        visibleCheck = null
                        updateSheet { it.copy(confirmUrl = null) }
                    }
                }

                override fun challengeOf(error: Throwable): NovelDownloadFlow.CheckTarget? {
                    val check = error as? NovelRuntimeException.Challenge ?: return null
                    val url = check.url ?: _state.value.site.takeIf { it.isNotBlank() } ?: return null
                    val host = url.toHttpUrlOrNull()?.host ?: return null
                    return NovelDownloadFlow.CheckTarget(host, url)
                }

                override fun onStep(step: NovelDownloadFlow.Step) {
                    updateSheet {
                        it.copy(
                            step = step,
                            progress = if (step ==
                                NovelDownloadFlow.Step.Running
                            ) {
                                null
                            } else {
                                it.progress
                            },
                        )
                    }
                }
            },
        )
        downloadFlow = flow
        try {
            when (val outcome = flow.run()) {
                is NovelDownloadFlow.Outcome.Done -> {
                    _state.update { it.copy(site = content.siteOf(novel).ifBlank { it.site }) }
                    val done = outcome.value
                    updateSheet {
                        it.copy(
                            active = null,
                            progress = null,
                            importedId = done.novelId,
                            replacedBy = done.novelId.takeIf { done.replaced },
                        )
                    }
                }
                is NovelDownloadFlow.Outcome.Failed -> {
                    val error = outcome.error
                    updateSheet {
                        it.copy(active = null, progress = null, error = errorOf(error), retry = file)
                    }
                }
                NovelDownloadFlow.Outcome.Cancelled -> {
                    currentCoroutineContext().ensureActive()
                    updateSheet { it.copy(active = null, progress = null, error = null) }
                }
            }
        } catch (e: CancellationException) {
            updateSheet { it.copy(active = null, progress = null, error = null) }
            throw e
        } finally {
            downloadFlow = null
        }
    }

    /** The check window the flow asked for was opened (its url is cleared so a rotation does not open it again). */
    fun checkWindowOpened() {
        updateSheet { it.copy(confirmUrl = null) }
    }

    /**
     * The user came back from the check window for [host]: the plugin learns the WebView's [userAgent]; a download that
     * waited for it restarts, otherwise the list is asked for again.
     */
    fun checkWindowClosed(host: String, userAgent: String?) {
        challengePassed(host, userAgent)
        val waiting = visibleCheck
        if (waiting != null) waiting.complete(true) else reloadBookFiles()
    }

    /** Stops the download that is running, or closes the sheet. */
    fun cancelBookFile() {
        downloadFlow?.cancel()
        visibleCheck?.complete(false)
        bookFileJob?.cancel()
        updateSheet { it.copy(active = null, progress = null) }
    }

    fun closeBookFiles() {
        downloadFlow?.cancel()
        bookFileJob?.cancel()
        _state.update { it.copy(bookFileSheet = null) }
    }

    private fun updateSheet(block: (BookFileSheet) -> BookFileSheet) {
        _state.update { state -> state.bookFileSheet?.let { state.copy(bookFileSheet = block(it)) } ?: state }
    }

    private fun errorOf(e: Throwable): BookFileError = when {
        e is NovelBookFileException -> when (e.reason) {
            NovelBookFileException.Reason.WebPage -> BookFileError.WebPage(e.host.orEmpty(), e.status ?: 0)
            NovelBookFileException.Reason.Archive -> BookFileError.Archive
            NovelBookFileException.Reason.Unknown -> BookFileError.Unknown
            NovelBookFileException.Reason.TooLarge -> BookFileError.TooLarge
        }
        e is NovelRuntimeException.Challenge -> BookFileError.Challenge(
            e.url ?: _state.value.site.takeIf {
                it.isNotBlank()
            },
        )
        else -> BookFileError.Message(e.message ?: e.toString())
    }
}
