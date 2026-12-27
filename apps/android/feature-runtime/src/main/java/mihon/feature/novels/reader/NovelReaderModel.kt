package mihon.feature.novels.reader

import android.content.Context
import android.net.Uri
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import mihon.core.archive.EpubBook
import mihon.core.archive.EpubTocEntry
import mihon.feature.novels.NovelAutoScroll
import mihon.feature.novels.NovelBookSearch
import mihon.feature.novels.NovelChapterContent
import mihon.feature.novels.NovelChapterOpening
import mihon.feature.novels.NovelContentException
import mihon.feature.novels.NovelContents
import mihon.feature.novels.NovelContinuous
import mihon.feature.novels.NovelReaderProfile
import mihon.feature.novels.NovelReaderProfiles
import mihon.feature.novels.NovelReaderSettings
import mihon.feature.novels.NovelReadingMath
import mihon.feature.novels.NovelWebHost
import mihon.feature.novels.runtime.novelJson
import mihon.feature.translation.BookPage
import mihon.feature.translation.BookTranslation
import shiori.domain.novel.model.Novel
import shiori.domain.novel.model.NovelAnnotation
import shiori.domain.novel.model.NovelChapter
import shiori.domain.novel.model.NovelIds
import shiori.domain.novel.model.NovelProgress
import tachiyomi.core.common.i18n.stringResource
import tachiyomi.i18n.MR
import yorin.core.translation.TranslationBookBlock
import kotlin.coroutines.resume
import kotlin.math.roundToInt
import mihon.app.di.FeatureRuntimeGraph as AppGraph

/**
 * The reader's state and the bridge protocol (`shared/novel-reader/README.md`): it opens chapters in the web reader,
 * saves the position, moves between chapters and decides when a chapter counts as read.
 */
class NovelReaderModel(
    private val graph: AppGraph,
    private val novelId: Long,
    private val startChapterId: Long,
    private val scope: CoroutineScope,
    context: Context,
    private val send: (JsonObject) -> Unit,
    /** Runs a script in the web reader and hands back its result (JSON-quoted), or null. */
    private val evaluate: (script: String, result: (String?) -> Unit) -> Unit = { _, _ -> },
) {
    /** Translate chapter: see [BookTranslation]. */
    val translation = BookTranslation(
        graph.translationService.engine,
        graph.translationPreferences.booksShow.get(),
        graph.translationPreferences.booksAhead::get,
        scope,
        object : BookPage {
            override suspend fun blocks(): List<TranslationBookBlock> = suspendCancellableCoroutine { cont ->
                evaluate(BookTranslation.BLOCKS_JS) { raw ->
                    val json = raw?.let {
                        runCatching { novelJson.parseToJsonElement(it).jsonPrimitive.content }.getOrNull()
                    }
                    cont.resume(json?.let { runCatching { BookTranslation.parseBlocks(it) }.getOrNull() }.orEmpty())
                }
            }

            override fun apply(translated: Map<Int, String>, show: String, rtl: Boolean) =
                evaluate(BookTranslation.applyJs(translated, show, rtl)) {}
        },
    )

    var novel by mutableStateOf<Novel?>(null)
        private set
    var chapters by mutableStateOf<List<NovelChapter>>(emptyList())
        private set
    var index by mutableIntStateOf(0)
        private set
    var loading by mutableStateOf(true)
        private set

    /**
     * The page has been given its theme and chapter. Until then the web view stays hidden: the bare page paints its
     * fallback cream for a frame, a white flash on a dark reader.
     */
    var pageShown by mutableStateOf(false)
        private set
    var failure by mutableStateOf<Throwable?>(null)
        private set
    var finishedBook by mutableStateOf(false)
        private set
    private var chromeShown by mutableStateOf(false)
    var chromeVisible: Boolean
        get() = chromeShown
        set(value) {
            chromeShown = value
            sendChrome()
        }
    var progression by mutableStateOf(0.0)
        private set
    var chapterWords by mutableIntStateOf(NovelReadingMath.FALLBACK_CHAPTER_WORDS)
        private set
    var settings by mutableStateOf(graph.novelPreferences.readerSettings(novelId))
    var perTitle by mutableStateOf(graph.novelPreferences.titleReaderSettings(novelId) != null)
    var pendingLink by mutableStateOf<String?>(null)

    /** What the reader reported for the status line: page x of y, minutes left at its measured pace. */
    var page by mutableIntStateOf(0)
        private set
    var pages by mutableIntStateOf(0)
        private set
    var minutesLeft by mutableStateOf<Double?>(null)
        private set

    /** Book-wide page and count the reader estimates from word counts; 0 when it has none. */
    var bookPage by mutableIntStateOf(0)
        private set
    var bookPages by mutableIntStateOf(0)
        private set

    var contentsTab by mutableStateOf<Int?>(null)
    var quickTab by mutableStateOf<Int?>(null)
    var settingsOpen by mutableStateOf(false)

    /** Battery level 0..1 for the `battery` status item. */
    var batteryLevel by mutableStateOf<Double?>(null)

    /** Whether auto-scroll (or the automatic page turn) is running; the stored speed alone never starts it. */
    var autoRunning by mutableStateOf(false)
        private set
    var profiles by mutableStateOf(graph.novelPreferences.profiles())
        private set

    enum class Speech { OFF, PLAYING, PAUSED }

    /** What the Mode chips pick: paged, scroll, or scroll that carries on into the next chapter. */
    enum class ReadingMode { PAGED, SCROLL, CONTINUOUS }

    private var continuous by mutableStateOf(graph.novelPreferences.readerContinuous.get())

    val readingMode: ReadingMode
        get() = when {
            settings.string("mode") == "paged" -> ReadingMode.PAGED
            continuous -> ReadingMode.CONTINUOUS
            else -> ReadingMode.SCROLL
        }

    /** Minutes until read aloud stops by itself; 0 = no timer. */
    var sleepMinutes by mutableIntStateOf(0)
        private set

    var speech by mutableStateOf(Speech.OFF)
        private set

    /** The sentence being read, for the mini player. */
    var spokenText by mutableStateOf<String?>(null)
        private set
    var voices by mutableStateOf<List<Pair<String, String>>>(emptyList())
        private set
    var speechFailed by mutableStateOf(false)
        private set

    /** Bookmarks and highlights of the whole novel, oldest first (`novel_annotation`). */
    var annotations by mutableStateOf<List<NovelAnnotation>>(emptyList())
        private set

    /** The page on view holds a bookmark (the ribbon is showing). */
    var bookmarked by mutableStateOf(false)
        private set

    /** Words per spine item of a book, for the whole-book scrubber and the contents' minutes. */
    var bookWords by mutableStateOf<Map<Long, Int>>(emptyMap())
        private set

    /** The search panel: the query, what each chapter holds and how far the search got. */
    var searchOpen by mutableStateOf(false)
    var searchQuery by mutableStateOf("")
        private set
    var searchResults by mutableStateOf<List<NovelBookSearch.ChapterHits>>(emptyList())
        private set
    var searching by mutableStateOf(false)
        private set
    var searchFailed by mutableIntStateOf(0)
        private set
    var matchCount by mutableIntStateOf(0)
        private set
    var matchAt by mutableIntStateOf(-1)
        private set

    /** The novel is bound to a tracker, so the end card can rate it. */
    var tracked by mutableStateOf(false)
        private set

    /** The open EPUB, for the web view's resource requests (read from another thread). */
    @Volatile
    var book: EpubBook? = null
        private set

    @Volatile
    var site: String = ""
        private set

    private val customFont = NovelCustomFont(context)
    private val appContext = context.applicationContext
    private var speaker: NovelSpeaker? = null
    private var sentenceIds: List<Int> = emptyList()
    private var sentenceTexts: List<String> = emptyList()
    private var spokenIndex by mutableIntStateOf(0)
    private var awaitingSentences = false
    private var pausedByFocus = false
    private var restartJob: Job? = null
    private val incognito = graph.basePreferences.incognitoMode.get()
    private val preferences = graph.novelPreferences
    private var systemDark = false
    private var reduceMotion = false
    private var ready = false
    private var content: NovelChapterContent? = null
    private var startAtEnd = false
    private var lastSave = 0L
    private var lastProgression = 0.0
    private var lastLocator: String? = null
    private var lastChapterId: Long? = null
    private var prefetched: Pair<Long, NovelChapterContent>? = null
    private var prefetching: Long? = null
    private var loadJob: Job? = null
    private var searchJob: Job? = null
    private var searchTimer: Job? = null
    private var pendingLocator: JsonObject? = null
    private var pendingProgression: Double? = null
    private var pendingMatch: Int? = null
    private var pendingSpeakId: Int? = null
    private val chapterHtml = HashMap<Long, String>()
    private val appendedContent = HashMap<Long, NovelChapterContent>()
    private var heldLast = -1
    private var heldFirst = -1
    private var continuingSpeech = false
    private var appending = false
    private var openSeq = 0
    private var sleepJob: Job? = null

    val isBook: Boolean get() = novel?.let { NovelIds.isBookEntry(it) } == true

    /** The book's own table of contents (empty for web novels and books without one). */
    val toc: List<EpubTocEntry> get() = book?.toc.orEmpty()

    val chapter: NovelChapter? get() = chapters.getOrNull(index)
    val previousChapter: NovelChapter? get() = chapters.getOrNull(index - 1)
    val nextChapter: NovelChapter? get() = chapters.getOrNull(index + 1)

    fun start(systemDark: Boolean, reduceMotion: Boolean) {
        this.systemDark = systemDark
        this.reduceMotion = reduceMotion
        scope.launch {
            val loaded = graph.novelRepository.getById(novelId)
            novel = loaded
            chapters = graph.novelChapterRepository.getByNovelId(novelId).sortedBy { it.sourceOrder }
            if (loaded != null) {
                book = if (NovelIds.isBookEntry(loaded)) graph.novelBookCache.book(loaded) else null
                site = graph.novelContent.siteOf(loaded)
            }
            index = chapters.indexOfFirst { it.id == startChapterId }.coerceAtLeast(0)
            reloadAnnotations()
            loadBookWords()
            tracked = runCatching { graph.novelTrackingManager.tracks(novelId).isNotEmpty() }.getOrDefault(false)
            if (chapter == null) {
                loading = false
                failure = NovelContentException(MISSING)
            } else {
                loadCurrent()
            }
        }
    }

    /** The reader leaves the screen: the position is saved and read aloud stops. */
    fun stop() {
        loadJob?.cancel()
        stopSpeech()
        saveNow()
    }

    fun release() {
        searchJob?.cancel()
        speaker?.release()
        speaker = null
    }

    fun batteryChanged(level: Double?) {
        if (level == batteryLevel) return
        batteryLevel = level
        sendSettings()
    }

    fun appearanceChanged(systemDark: Boolean) {
        this.systemDark = systemDark
        sendSettings()
    }

    fun retry() = loadCurrent()

    /** The user solved the plugin site's browser check: tell the plugin and load the chapter again. */
    fun challengePassed(host: String, userAgent: String?) {
        val novel = novel ?: return
        scope.launch {
            runCatching { graph.novelSourceManager.plugin(novel.sourceId).challengePassed(host, userAgent) }
            loadCurrent()
        }
    }

    private fun loadCurrent() {
        val novel = novel ?: return
        val chapter = chapter ?: return
        loadJob?.cancel()
        loading = true
        failure = null
        content = null
        progression = if (chapter.read) 0.0 else chapter.progress
        loadJob = scope.launch {
            try {
                val loaded = prefetched?.takeIf { it.first == chapter.id }?.second
                    ?: graph.novelContent.load(novel, chapter)
                content = loaded
                chapterWords = loaded.words
                loading = false
                openIfReady()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                loading = false
                failure = e
            }
        }
    }

    private fun openIfReady() {
        val content = content ?: return
        val chapter = chapter ?: return
        if (!ready) return
        val chosen = pendingLocator
        pendingLocator = null
        val progression = pendingProgression
        pendingProgression = null
        val locator = when {
            chosen != null -> chosen
            startAtEnd || chapter.read || progression != null -> null
            else -> chapter.locator?.let { runCatching { novelJson.parseToJsonElement(it) as? JsonObject }.getOrNull() }
        }
        if (!pageShown) {
            // The first position message shows the page; this is the fallback for a chapter that sends none
            scope.launch {
                delay(PAGE_REVEAL_FALLBACK_MS)
                pageShown = true
            }
        }
        lastSave = System.currentTimeMillis()
        lastProgression = if (chapter.read) 0.0 else chapter.progress
        chapterHtml.clear()
        chapterHtml[chapter.id] = content.html
        appendedContent.clear()
        heldLast = index
        heldFirst = index
        openSeq++
        bookmarked = false
        translation.onChapterOpened()
        send(
            buildJsonObject {
                put("type", "continuous")
                put("on", continuousOn)
            },
        )
        val opening = NovelChapterOpening.of(chapter.name, chapter.number.takeIf { it >= 0 }, isBook)
        val upcoming = nextChapter
        send(
            buildJsonObject {
                put("type", "open")
                put("html", content.html)
                put("baseUrl", content.baseUrl)
                put("chapter", chapter.id)
                put("title", opening.title)
                if (opening.kicker.isNotEmpty()) put("kicker", opening.kicker)
                if (isBook) novel?.title?.let { put("book", it) }
                put("settings", bridgeSettings())
                put("chapterIndex", index)
                val known = knownWords(content)
                put("chapters", JsonArray(known.first.map { JsonPrimitive(it) }))
                if (known.second) put("chaptersEstimated", true)
                content.css?.let { put("css", it) }
                locator?.let { put("locator", it) }
                if (upcoming != null && !continuousOn) {
                    put(
                        "next",
                        buildJsonObject {
                            put("title", upcoming.name)
                            minutesOf(upcoming)?.let {
                                put("detail", appContext.stringResource(MR.strings.novels_minutes_short, it))
                            }
                        },
                    )
                }
            },
        )
        sendAnnotations()
        ensureAhead()
        if (searchOpen && NovelBookSearch.valid(searchQuery)) {
            val step = pendingMatch
            pendingMatch = null
            sendSearch(step)
        }
        if (awaitingSentences) requestSentences()
        if (startAtEnd) {
            startAtEnd = false
            // The reader lays the chapter out when it opens; a moment later the last page can be asked for.
            scope.launch {
                delay(250)
                send(
                    buildJsonObject {
                        put("type", "goto")
                        put("progression", 1.0)
                    },
                )
            }
        } else if (progression != null && chosen == null) {
            scope.launch {
                delay(250)
                send(
                    buildJsonObject {
                        put("type", "goto")
                        put("progression", progression.coerceIn(0.0, 1.0))
                    },
                )
            }
        }
    }

    /**
     * Words per chapter in reading order, and whether any is a guess. A book knows every chapter; a web novel only the
     * open one, so the others get the average of what is known.
     */
    private fun knownWords(open: NovelChapterContent): Pair<List<Int>, Boolean> {
        if (isBook) return chapters.map { bookWords[it.id] ?: averageWords() } to chapters.any { it.id !in bookWords }
        val average = open.words.coerceAtLeast(1)
        return chapters.mapIndexed { i, _ -> if (i == index) open.words else average } to (chapters.size > 1)
    }

    /** Minutes to read [chapter] at the reader's pace, when its length is known. */
    private fun minutesOf(chapter: NovelChapter): Int? {
        val words = bookWords[chapter.id] ?: return null
        val wpm = preferences.readerPace.get().takeIf { it > 0 }?.toDouble() ?: preferences.wordsPerMinute
        return NovelReadingMath.minutes(words.toDouble(), wpm).roundToInt().coerceAtLeast(1)
    }

    /** Opens chapter [newIndex]; with a [locator] or a [progression] (0..1) it lands there instead of the saved place. */
    fun open(newIndex: Int, atEnd: Boolean = false, locator: JsonObject? = null, progression: Double? = null) {
        if (newIndex !in chapters.indices) return
        saveNow()
        if (speech != Speech.OFF) {
            speaker?.pause()
            sentenceIds = emptyList()
            sentenceTexts = emptyList()
            spokenIndex = 0
            awaitingSentences = true
            spokenText = null
        }
        index = newIndex
        startAtEnd = atEnd
        pendingLocator = locator
        pendingProgression = progression
        this.progression = progression ?: 0.0
        finishedBook = false
        loadCurrent()
    }

    fun openNext() = open(index + 1)

    fun openPrevious() = open(index - 1, atEnd = true)

    /** A chapter by its zip path, for links inside an EPUB. */
    private fun openChapter(href: String): Boolean {
        val path = href.substringBefore('#')
        val target = chapters.indexOfFirst { it.url == path }
        if (target < 0) return false
        open(target)
        return true
    }

    fun seek(value: Double) {
        send(
            buildJsonObject {
                put("type", "goto")
                put("progression", value.coerceIn(0.0, 1.0))
            },
        )
    }

    fun pageTurn(forward: Boolean) {
        send(buildJsonObject { put("type", if (forward) "next" else "prev") })
    }

    private fun bridgeSettings() = settings.toBridge(runtime())

    private fun runtime(): NovelReaderSettings.Runtime {
        val name = settings.string("customFontName")
        val ready = customFont.fileName != null && name.isNotEmpty()
        val seed = preferences.readerPace.get().takeIf { it > 0 } ?: preferences.wordsPerMinute.roundToInt()
        return NovelReaderSettings.Runtime(
            book = isBook,
            batteryLevel = batteryLevel,
            systemDark = systemDark,
            reduceMotion = reduceMotion,
            wpm = seed,
            customFontReady = ready,
            autoRunning = autoRunning,
            fontFaces = if (ready) {
                JsonArray(
                    NovelReaderSettings.BUNDLED_FACES + NovelReaderSettings.customFace(name, customFont.fileName!!),
                )
            } else {
                NovelReaderSettings.BUNDLED_FACES
            },
        )
    }

    private fun sendSettings() {
        if (!ready) return
        send(
            buildJsonObject {
                put("type", "settings")
                put("settings", bridgeSettings())
            },
        )
        if (translation.state.active) {
            scope.launch {
                delay(TRANSLATION_REAPPLY_MS)
                translation.reapply()
            }
        }
    }

    fun settingsChanged(updated: NovelReaderSettings = settings) {
        val before = settings
        settings = updated
        if (updated.autoScroll != before.autoScroll) autoRunning = updated.autoScroll > 0
        if (speech == Speech.PLAYING && (updated.ttsRate != before.ttsRate || updated.ttsVoice != before.ttsVoice)) {
            restartSpeech()
        }
        preferences.saveReaderSettings(updated, novelId, perTitle)
        sendSettings()
    }

    /** Starts or stops auto-scroll at the stored speed (3 when none was chosen). */
    fun toggleAuto() {
        if (autoRunning) {
            autoRunning = false
            sendSettings()
        } else if (settings.autoScroll == 0) {
            settingsChanged(settings.with("autoScroll", NovelAutoScroll.DEFAULT))
        } else {
            autoRunning = true
            sendSettings()
        }
    }

    /** Sets the auto-scroll speed without starting it when it is paused. */
    fun setAutoSpeed(speed: Int) {
        val running = autoRunning
        settingsChanged(settings.with("autoScroll", NovelAutoScroll.clamp(speed)))
        if (!running) {
            autoRunning = false
            sendSettings()
        }
    }

    fun autoFaster(faster: Boolean) = setAutoSpeed(NovelAutoScroll.step(settings.autoScroll, faster))

    /** Continuous scroll is on: scroll mode with the next chapter appended below the open one. */
    val continuousOn: Boolean get() = readingMode == ReadingMode.CONTINUOUS

    /** Changes the reading mode; the chapter opens again at the same place, as the layout changes. */
    fun setReadingMode(mode: ReadingMode) {
        if (mode == readingMode) return
        continuous = mode == ReadingMode.CONTINUOUS
        preferences.readerContinuous.set(continuous)
        val locator = lastLocator?.let { runCatching { novelJson.parseToJsonElement(it) as? JsonObject }.getOrNull() }
        settingsChanged(settings.with("mode", if (mode == ReadingMode.PAGED) "paged" else "scroll"))
        open(index, locator = locator, progression = if (locator == null) progression else null)
    }

    /** Holds one chapter below the one being read, and one above it, so the reader never runs out of text. */
    private fun ensureAhead() {
        if (!continuousOn || appending || !ready || loading) return
        val below = NovelContinuous.nextToAppend(chapters.size, index, heldLast)
        val above = if (below == null) NovelContinuous.previousToPrepend(index, heldFirst) else null
        hold(below ?: above ?: return, before = below == null)
    }

    private fun hold(target: Int, before: Boolean) {
        val novel = novel ?: return
        val next = chapters[target]
        val seq = openSeq
        appending = true
        scope.launch {
            try {
                val loaded = prefetched?.takeIf { it.first == next.id }?.second
                    ?: graph.novelContent.load(novel, next)
                if (seq != openSeq || !continuousOn) return@launch
                val opening = NovelChapterOpening.of(next.name, next.number.takeIf { it >= 0 }, isBook)
                appendedContent[next.id] = loaded
                chapterHtml[next.id] = loaded.html
                if (before) heldFirst = target else heldLast = target
                send(
                    buildJsonObject {
                        put("type", "append")
                        put("html", loaded.html)
                        put("baseUrl", loaded.baseUrl)
                        put("chapter", next.id)
                        put("title", opening.title)
                        if (opening.kicker.isNotEmpty()) put("kicker", opening.kicker)
                        put("chapterIndex", target)
                        if (before) put("before", true)
                    },
                )
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                // Tried again when the reading goes on (a position message) or the reader crosses into this chapter.
            } finally {
                appending = false
            }
            ensureAhead()
        }
    }

    private fun sendChrome() {
        if (!ready) return
        send(
            buildJsonObject {
                put("type", "chrome")
                put("on", chromeShown)
            },
        )
    }

    /** The reading line crossed into [message]'s chapter: it is the chapter being read now. */
    private fun chapterActive(message: JsonObject) {
        val id = message["chapter"].asLong() ?: return
        val target = chapters.indexOfFirst { it.id == id }
        if (target < 0 || target == index) return
        if (NovelContinuous.finishedLeaving(index, target)) {
            save(null, markRead = true, forceProgress = 1.0)
        } else {
            saveNow()
        }
        val carryOn = continuingSpeech && speech == Speech.PLAYING
        continuingSpeech = false
        if (speech != Speech.OFF && !carryOn) stopSpeech()
        index = target
        progression = 0.0
        appendedContent[id]?.let {
            content = it
            chapterWords = it.words
        }
        lastSave = System.currentTimeMillis()
        lastProgression = 0.0
        lastLocator = null
        lastChapterId = id
        bookmarked = false
        sendAnnotations()
        if (carryOn) {
            sentenceIds = emptyList()
            sentenceTexts = emptyList()
            awaitingSentences = true
            requestSentences()
        }
        ensureAhead()
    }

    /** The chapter's address in a web view, when it has one (a local file has none). */
    suspend fun chapterWebUrl(): String? {
        val novel = novel?.takeIf { NovelIds.hasPlugin(it) } ?: return null
        val chapter = chapter ?: return null
        return runCatching { graph.novelSourceManager.plugin(novel.sourceId).resolveUrl(chapter.url) }
            .getOrNull()?.takeIf { it.startsWith("http") }
    }

    val canOpenInWebView: Boolean get() = novel?.let { NovelIds.hasPlugin(it) } == true

    /** The system selection menu's Highlight. */
    fun highlightSelection() = send(
        buildJsonObject {
            put("type", "highlightSelection")
            put("color", 0)
        },
    )

    /** Copies the font file the user picked in and switches to it. Returns false when it is no font. */
    suspend fun importFont(uri: Uri): Boolean {
        val name = withContext(Dispatchers.IO) { runCatching { customFont.import(uri) }.getOrNull() } ?: return false
        settingsChanged(settings.with("customFontName", name).with("font", "custom"))
        return true
    }

    fun removeFont() {
        customFont.remove()
        settingsChanged(settings.with("customFontName", "").with("font", "newsreader"))
    }

    fun customFontFile() = customFont.file

    fun saveProfile(name: String) {
        val clean = name.trim().take(NovelReaderSettings.MAX_PROFILE_NAME)
        if (clean.isEmpty()) return
        val entry = NovelReaderProfile(clean, settings)
        val existing = profiles.indexOfFirst { it.name.equals(clean, ignoreCase = true) }
        val next = when {
            existing >= 0 -> profiles.toMutableList().also { it[existing] = entry }
            NovelReaderProfiles.canAdd(profiles) -> profiles + entry
            else -> return
        }
        profiles = next
        preferences.saveProfiles(next)
    }

    fun deleteProfile(profile: NovelReaderProfile) {
        profiles = profiles - profile
        preferences.saveProfiles(profiles)
    }

    fun applyProfile(profile: NovelReaderProfile) = settingsChanged(profile.settings)

    fun usePerTitle(value: Boolean) {
        perTitle = value
        settingsChanged()
    }

    /** One message of the reader (`window.NovelHost.post`). */
    fun onMessage(text: String) {
        val message = runCatching { novelJson.parseToJsonElement(text) as? JsonObject }.getOrNull() ?: return
        when (message.string("type")) {
            "ready" -> {
                ready = true
                sendChrome()
                send(
                    buildJsonObject {
                        put("type", "hostSelection")
                        put("on", true)
                    },
                )
                openIfReady()
            }
            "position" -> position(message)
            "chapterEnd" -> finishChapter()
            "chapterActive" -> chapterActive(message)
            "chapterStart" -> if (previousChapter != null) openPrevious()
            "tapCentre" -> chromeVisible = !chromeVisible
            "linkTapped" -> link(message)
            "ttsSentences" -> sentencesReceived(message)
            "searchResult" -> {
                matchCount = message.number("count")?.toInt() ?: 0
                matchAt = message.number("current")?.toInt() ?: -1
            }
            "annotate" -> annotate(message)
            "bookmark" -> bookmark(message)
            "readAloudHere" -> readAloudHere(message)
        }
    }

    // ---- annotations ------------------------------------------------------------------------------------

    private suspend fun reloadAnnotations() {
        annotations = runCatching { graph.novelAnnotationRepository.getByNovelId(novelId) }.getOrDefault(emptyList())
        sendAnnotations()
    }

    /** The open chapter's bookmarks and highlights, which the reader draws (every message replaces the list). */
    private fun sendAnnotations() {
        val chapter = chapter ?: return
        if (!ready) return
        val items = annotations.filter { it.chapterUrl == chapter.url }.mapNotNull { a ->
            val locator = runCatching { novelJson.parseToJsonElement(a.locator) as? JsonObject }.getOrNull()
                ?: return@mapNotNull null
            buildJsonObject {
                put("id", a.id)
                put("kind", if (a.kind == NovelAnnotation.KIND_HIGHLIGHT) "highlight" else "bookmark")
                put("locator", locator)
                put("color", a.color)
                put("text", a.text)
                put("note", a.note)
            }
        }
        send(
            buildJsonObject {
                put("type", "annotations")
                put("items", JsonArray(items))
            },
        )
    }

    private fun annotate(message: JsonObject) {
        val chapter = chapter ?: return
        val id = message["id"].asLong()
        scope.launch {
            runCatching {
                val repo = graph.novelAnnotationRepository
                when (message.string("action")) {
                    "add" -> {
                        val locator = message["locator"] as? JsonObject ?: return@runCatching
                        repo.save(
                            NovelAnnotation.create(
                                novelId = novelId,
                                chapterUrl = chapter.url,
                                locator = locator.toString(),
                                kind = NovelAnnotation.KIND_HIGHLIGHT,
                                color = message["color"].asLong() ?: 0L,
                                text = message.string("text").orEmpty(),
                                note = message.string("note").orEmpty(),
                            ),
                        )
                    }
                    "update" -> annotations.firstOrNull { it.id == id }?.let { current ->
                        repo.save(
                            current.copy(
                                color = message["color"].asLong() ?: current.color,
                                note = message.string("note") ?: current.note,
                            ),
                        )
                    }
                    "remove" -> id?.let { repo.delete(it) }
                }
            }
            reloadAnnotations()
        }
    }

    private fun bookmark(message: JsonObject) {
        val chapter = chapter ?: return
        val id = message["id"].asLong()
        scope.launch {
            runCatching {
                val repo = graph.novelAnnotationRepository
                when (message.string("action")) {
                    "add" -> {
                        val locator = message["locator"] as? JsonObject ?: return@runCatching
                        repo.save(
                            NovelAnnotation.create(
                                novelId = novelId,
                                chapterUrl = chapter.url,
                                locator = locator.toString(),
                                kind = NovelAnnotation.KIND_BOOKMARK,
                                text = message.string("text").orEmpty(),
                            ),
                        )
                    }
                    "remove" -> id?.let { repo.delete(it) }
                }
            }
            reloadAnnotations()
        }
    }

    /** The end card: a 1..10 score for every tracker the novel is bound to. */
    fun rate(score: Int) {
        scope.launch {
            runCatching {
                graph.novelTrackingManager.tracks(novelId).forEach { graph.novelTrackingManager.setScore(it, score) }
            }
        }
    }

    /** The end card: every chapter counts as read. */
    fun markFinished() {
        scope.launch {
            runCatching { graph.novelChapterRepository.setRead(chapters.map { it.id }, true) }
            chapters = chapters.map { it.copy(read = true) }
        }
    }

    fun dismissEnd() {
        finishedBook = false
    }

    fun readAgain() {
        finishedBook = false
        open(0, progression = 0.0)
    }

    fun toggleBookmark() = send(buildJsonObject { put("type", "toggleBookmark") })

    fun deleteAnnotation(annotation: NovelAnnotation) {
        scope.launch {
            runCatching { graph.novelAnnotationRepository.delete(annotation.id) }
            reloadAnnotations()
        }
    }

    /** Opens the place an annotation points at, in its chapter. */
    fun openAnnotation(annotation: NovelAnnotation) {
        val target = chapters.indexOfFirst { it.url == annotation.chapterUrl }
        val locator = runCatching { novelJson.parseToJsonElement(annotation.locator) as? JsonObject }.getOrNull()
        goTo(target, locator)
    }

    /** Opens chapter [target] (by index) at its top, or at [locator] when there is one. */
    fun goTo(target: Int, locator: JsonObject? = null) {
        if (target !in chapters.indices) return
        if (target == index) {
            if (locator != null) {
                send(
                    buildJsonObject {
                        put("type", "goto")
                        put("locator", locator)
                    },
                )
            } else {
                seek(0.0)
            }
        } else {
            open(target, locator = locator, progression = if (locator == null) 0.0 else null)
        }
    }

    private fun readAloudHere(message: JsonObject) {
        val id = message["id"].asLong()?.toInt() ?: return
        pendingSpeakId = id
        speechFailed = false
        speakerOrNew()
        speech = Speech.PLAYING
        awaitingSentences = true
        requestSentences()
    }

    // ---- scrubber ----------------------------------------------------------------------------------------

    private suspend fun loadBookWords() {
        val open = book ?: return
        val rows = chapters
        bookWords = withContext(Dispatchers.IO) {
            rows.associate { chapter ->
                chapter.id to
                    (open.read(chapter.url)?.let { NovelReadingMath.wordCount(String(it, Charsets.UTF_8)) } ?: 0)
            }
        }
    }

    private fun averageWords(): Int {
        val known = bookWords.values.filter { it > 0 }
        return if (known.isEmpty()) NovelReadingMath.FALLBACK_CHAPTER_WORDS else known.sum() / known.size
    }

    /** The chapters laid end to end by their words (a book's whole-book scrubber). */
    fun segments(): List<NovelContents.Segment> =
        NovelContents.segments(chapters.map { it.id to it.name }, { bookWords[it] }, averageWords())

    /** The scrubber's value: the whole book for a book, the chapter for a web novel. */
    fun scrubValue(segments: List<NovelContents.Segment>): Double {
        val id = chapter?.id
        return if (isBook && segments.isNotEmpty() && id != null) {
            NovelContents.toBook(segments, id, progression)
        } else {
            progression
        }
    }

    /** Moves to [value] on the scrubber (a whole-book position for a book). */
    fun scrubTo(value: Double, segments: List<NovelContents.Segment>) {
        if (!isBook || segments.isEmpty()) {
            seek(value)
            return
        }
        val (segment, inChapter) = NovelContents.fromBook(segments, value) ?: return
        val target = chapters.indexOfFirst { it.id == segment.id }
        if (target == index) seek(inChapter) else open(target, progression = inChapter)
    }

    /** "Chapter name · 31%" for the scrubber's tooltip. */
    fun scrubLabel(value: Double, segments: List<NovelContents.Segment>): String {
        val percent = "${NovelReadingMath.percent(value)}%"
        if (!isBook || segments.isEmpty()) return percent
        val segment = NovelContents.fromBook(segments, value)?.first ?: return percent
        val page = if (bookPages > 0) {
            appContext.stringResource(
                MR.strings.novels_rd_book_page,
                (value * bookPages).roundToInt().coerceIn(1, bookPages),
            )
        } else {
            percent
        }
        return "$page · ${segment.name}"
    }

    // ---- search in the book ------------------------------------------------------------------------------

    /** Chapters a search covers: all of a book, the downloaded ones and the open one of a web novel. */
    fun searchScopeChapters(): List<NovelBookSearch.Chapter> = NovelBookSearch.scope(
        chapters.map { NovelBookSearch.Chapter(it.id, it.name, it.downloaded) },
        all = isBook,
        openId = chapter?.id,
    )

    fun openSearch() {
        searchOpen = true
        chromeVisible = false
    }

    fun closeSearch() {
        searchOpen = false
        searchJob?.cancel()
        searchTimer?.cancel()
        searching = false
        matchCount = 0
        matchAt = -1
        send(
            buildJsonObject {
                put("type", "search")
                put("query", "")
            },
        )
    }

    fun searchChanged(text: String) {
        searchQuery = text
        searchTimer?.cancel()
        searchTimer = scope.launch {
            delay(SEARCH_DEBOUNCE)
            runSearch()
        }
    }

    private fun sendSearch(step: Int?) {
        send(
            buildJsonObject {
                put("type", "search")
                put("query", searchQuery.trim())
            },
        )
        repeat(step ?: 0) {
            send(
                buildJsonObject {
                    put("type", "searchStep")
                    put("dir", 1)
                },
            )
        }
    }

    fun stepMatch(direction: Int) {
        send(
            buildJsonObject {
                put("type", "searchStep")
                put("dir", direction)
            },
        )
    }

    private fun runSearch() {
        searchJob?.cancel()
        searchResults = emptyList()
        searchFailed = 0
        val query = searchQuery.trim()
        if (!NovelBookSearch.valid(query)) {
            searching = false
            matchCount = 0
            matchAt = -1
            sendSearch(null)
            return
        }
        send(
            buildJsonObject {
                put("type", "search")
                put("query", query)
            },
        )
        val novel = novel ?: return
        val list = searchScopeChapters()
        searching = true
        searchJob = scope.launch {
            val hits = arrayOfNulls<NovelBookSearch.ChapterHits>(list.size)
            val gate = kotlinx.coroutines.sync.Semaphore(SEARCH_PARALLEL)
            val failed = java.util.concurrent.atomic.AtomicInteger()
            kotlinx.coroutines.coroutineScope {
                list.forEachIndexed { i, entry ->
                    launch {
                        gate.acquire()
                        try {
                            val html = chapterHtml[entry.id] ?: withContext(Dispatchers.IO) {
                                graph.novelContent.load(novel, chapters.first { it.id == entry.id }).html
                            }
                            val found = withContext(Dispatchers.Default) { NovelBookSearch.hits(html, query) }
                            if (found.isNotEmpty()) hits[i] = NovelBookSearch.ChapterHits(entry.id, entry.name, found)
                        } catch (e: CancellationException) {
                            throw e
                        } catch (_: Exception) {
                            failed.incrementAndGet()
                        } finally {
                            gate.release()
                        }
                        searchResults = hits.filterNotNull()
                    }
                }
            }
            searchFailed = failed.get()
            searching = false
        }
    }

    /** Opens a search hit: its chapter, with the reader's own marking stepped to that match. */
    fun openHit(chapterId: Long, ordinal: Int) {
        val target = chapters.indexOfFirst { it.id == chapterId }
        if (target < 0) return
        searchOpen = true
        if (target == index) {
            sendSearch(null)
            repeat(ordinal) { stepMatch(1) }
        } else {
            pendingMatch = ordinal
            open(target, progression = 0.0)
        }
    }

    private fun position(message: JsonObject) {
        pageShown = true
        val locator = message["locator"] as? JsonObject ?: return
        val progress = locator.number("progression") ?: return
        if (locator["chapter"].asLong() != chapter?.id) return
        locator.number("block")?.toInt()?.let(translation::onPosition)
        progression = progress.coerceIn(0.0, 1.0)
        val page = message["page"].asLong()?.toInt() ?: 0
        val pages = message["pages"].asLong()?.toInt() ?: 0
        this.page = page
        this.pages = pages
        minutesLeft = message.number("minutesLeft")
        bookPage = message.number("bookPage")?.toInt() ?: 0
        bookPages = message.number("bookPages")?.toInt() ?: 0
        bookmarked = (message["bookmarked"] as? JsonPrimitive)?.booleanOrNull == true
        message.number("wpm")?.roundToInt()?.takeIf { it in 50..1500 }?.let {
            if (kotlin.math.abs(it - preferences.readerPace.get()) >= 5) preferences.readerPace.set(it)
        }
        val atEnd = (pages > 0 && page >= pages - 1 && progression > 0.9) || progression >= 0.985
        save(locator.toString(), atEnd)
        if (progression > 0.6) prefetchNext()
        if (progression > 0.4) ensureAhead()
    }

    private fun finishChapter() {
        if (continuousOn && nextChapter != null) {
            // The next chapter is on its way below this one: the reader just got to the end first.
            ensureAhead()
            return
        }
        save(null, markRead = true, forceProgress = 1.0)
        if (nextChapter != null) {
            openNext()
        } else {
            finishedBook = true
            chromeVisible = true
        }
    }

    private fun link(message: JsonObject) {
        val href = message.string("href") ?: return
        if ((message["external"] as? JsonPrimitive)?.booleanOrNull == true) {
            val scheme = href.substringBefore(':', "").lowercase()
            if (scheme in setOf("http", "https", "mailto")) pendingLink = href
        } else {
            NovelWebHost.parseBook(href)?.takeIf { it.first == novelId }?.let { openChapter(it.second) }
        }
    }

    private fun save(locator: String?, markRead: Boolean, forceProgress: Double? = null) {
        val chapter = chapter ?: return
        val now = System.currentTimeMillis()
        val elapsed = (now - lastSave).coerceIn(0, 30_000)
        lastSave = now
        val delta = progression - lastProgression
        if (delta > 0 && delta < 0.2) preferences.recordReading(delta * chapterWords, elapsed)
        lastProgression = progression
        if (locator != null) lastLocator = locator
        lastChapterId = chapter.id
        if (incognito) return
        val shownProgress = forceProgress ?: progression
        val stored = if (markRead) null else lastLocator
        chapters = chapters.toMutableList().also {
            it[index] = chapter.copy(
                read = chapter.read || markRead,
                progress = shownProgress,
                locator = stored,
            )
        }
        val write = NovelProgress(stored, shownProgress, markRead, elapsed)
        scope.launch {
            runCatching { graph.novelChapterRepository.saveProgress(chapter.id, write) }
            // Forward only: a chapter before the tracker's is never sent
            if (markRead) runCatching { graph.novelTrackingManager.chapterRead(novelId, chapter) }
        }
    }

    /** Flushes the position when the reader closes or the chapter changes. */
    private fun saveNow() {
        if (incognito || lastChapterId != chapter?.id || lastLocator == null) return
        save(lastLocator, progression >= 0.985)
    }

    private fun prefetchNext() {
        val novel = novel ?: return
        val next = nextChapter ?: return
        if (prefetched?.first == next.id || prefetching == next.id) return
        prefetching = next.id
        scope.launch {
            val loaded = runCatching { graph.novelContent.load(novel, next) }.getOrNull()
            if (loaded != null) prefetched = next.id to loaded
            prefetching = null
        }
    }

    // ---- read aloud -------------------------------------------------------------------------------------

    private val speakerListener = object : NovelSpeaker.Listener {
        override fun onSentence(index: Int) {
            spokenIndex = index
            spokenText = sentenceTexts.getOrNull(index)
            sentenceIds.getOrNull(index)?.let { highlight(it) }
        }

        override fun onFinished() {
            highlight(null)
            if (speech != Speech.PLAYING) return
            val following = nextChapter
            if (following != null && continuousOn && heldLast > index) {
                continuingSpeech = true
                send(
                    buildJsonObject {
                        put("type", "activateChapter")
                        put("chapter", following.id)
                    },
                )
            } else if (following != null) {
                awaitingSentences = true
                openNext()
            } else {
                stopSpeech()
            }
        }

        override fun onError() {
            speechFailed = true
            stopSpeech()
        }

        override fun onFocus(gained: Boolean) {
            if (!gained && speech == Speech.PLAYING) {
                pausedByFocus = true
                pauseSpeech()
            } else if (gained && pausedByFocus && speech == Speech.PAUSED) {
                pausedByFocus = false
                resumeSpeech()
            }
        }
    }

    private fun speakerOrNew() = speaker ?: NovelSpeaker(appContext, speakerListener).also { speaker = it }

    /** Fills [voices] (id and label), once the engine is up. */
    suspend fun loadVoices() {
        val engine = speakerOrNew()
        repeat(VOICE_TRIES) {
            val list = engine.voices()
            if (list.isNotEmpty() || engine.failed) {
                voices = list.map { it.name to "${it.locale.displayName} · ${it.name}" }
                return
            }
            delay(VOICE_WAIT)
        }
    }

    val speechSentences: Int get() = sentenceTexts.size
    val speechAt: Int get() = spokenIndex

    fun nextSentence() = skipSentence(1)

    fun previousSentence() = skipSentence(-1)

    private fun skipSentence(by: Int) {
        if (sentenceTexts.isEmpty() || speech == Speech.OFF) return
        val to = (spokenIndex + by).coerceIn(0, sentenceTexts.lastIndex)
        spokenIndex = to
        if (speech == Speech.PLAYING) speakFrom(to)
    }

    /** Jumps to a place in the chapter's sentences, 0..1. */
    fun seekSpeech(fraction: Double) {
        if (sentenceTexts.isEmpty() || speech == Speech.OFF) return
        val to = (fraction.coerceIn(0.0, 1.0) * sentenceTexts.lastIndex).roundToInt()
        spokenIndex = to
        if (speech == Speech.PLAYING) speakFrom(to) else spokenText = sentenceTexts.getOrNull(to)
    }

    /** Minutes of reading aloud left in the chapter at the current rate (about 160 words a minute at 1x). */
    fun speechMinutesLeft(): Int {
        val words = sentenceTexts.drop(spokenIndex).sumOf { it.split(' ').size }
        return (words / (SPEECH_WPM * settings.ttsRate)).roundToInt().coerceAtLeast(if (words > 0) 1 else 0)
    }

    fun setSpeechRate(rate: Double) = settingsChanged(settings.with("ttsRate", rate.coerceIn(0.5, 2.0)))

    /** Stops reading aloud after [minutes]; 0 clears the timer. */
    fun setSleepTimer(minutes: Int) {
        sleepJob?.cancel()
        sleepMinutes = minutes
        if (minutes <= 0) return
        sleepJob = scope.launch {
            delay(minutes * 60_000L)
            sleepMinutes = 0
            stopSpeech()
        }
    }

    fun dismissSpeechError() {
        speechFailed = false
    }

    fun startSpeech() {
        speechFailed = false
        speakerOrNew()
        speech = Speech.PLAYING
        awaitingSentences = true
        requestSentences()
    }

    fun pauseSpeech() {
        if (speech != Speech.PLAYING) return
        speaker?.pause()
        speech = Speech.PAUSED
    }

    fun resumeSpeech() {
        if (speech != Speech.PAUSED) return
        speech = Speech.PLAYING
        if (sentenceTexts.isEmpty()) {
            awaitingSentences = true
            requestSentences()
        } else {
            speakFrom(spokenIndex)
        }
    }

    fun stopSpeech() {
        restartJob?.cancel()
        sleepJob?.cancel()
        sleepMinutes = 0
        if (speech != Speech.OFF) highlight(null)
        speaker?.stop()
        speech = Speech.OFF
        awaitingSentences = false
        pausedByFocus = false
        spokenText = null
        sentenceIds = emptyList()
        sentenceTexts = emptyList()
    }

    private fun restartSpeech() {
        restartJob?.cancel()
        restartJob = scope.launch {
            delay(RESTART_DELAY)
            if (speech == Speech.PLAYING && sentenceTexts.isNotEmpty()) speakFrom(spokenIndex)
        }
    }

    private fun requestSentences() {
        if (!ready || loading) return
        send(
            buildJsonObject {
                put("type", "tts")
                put("action", "sentences")
            },
        )
    }

    private fun highlight(id: Int?) {
        send(
            buildJsonObject {
                put("type", "tts")
                put("action", "highlight")
                put("id", id?.let { JsonPrimitive(it) } ?: JsonNull)
            },
        )
    }

    private fun sentencesReceived(message: JsonObject) {
        if (!awaitingSentences) return
        if ((message["chapter"] as? JsonPrimitive)?.contentOrNull != chapter?.id?.toString()) return
        awaitingSentences = false
        val list = (message["sentences"] as? JsonArray).orEmpty().mapNotNull { item ->
            val obj = item as? JsonObject ?: return@mapNotNull null
            val text = obj.string("text")?.takeIf { it.isNotBlank() } ?: return@mapNotNull null
            (obj["id"].asLong()?.toInt() ?: return@mapNotNull null) to text
        }
        sentenceIds = list.map { it.first }
        sentenceTexts = list.map { it.second }
        val startId = pendingSpeakId ?: message["start"].asLong()?.toInt() ?: 0
        pendingSpeakId = null
        spokenIndex = sentenceIds.indexOf(startId).coerceAtLeast(0)
        if (speech != Speech.PLAYING) return
        if (sentenceTexts.isEmpty()) {
            speakerListener.onFinished()
        } else {
            speakFrom(spokenIndex)
        }
    }

    private fun speakFrom(index: Int) {
        spokenIndex = index
        speakerOrNew().speak(sentenceTexts, index, settings.ttsRate, settings.ttsVoice)
    }

    private fun JsonObject.string(key: String) = (this[key] as? JsonPrimitive)?.contentOrNull

    private fun JsonObject.number(key: String) = (this[key] as? JsonPrimitive)?.doubleOrNull

    private fun JsonElement?.asLong(): Long? = (this as? JsonPrimitive)?.let { it.longOrNull ?: it.intOrNull?.toLong() }

    private companion object {
        private const val TRANSLATION_REAPPLY_MS = 600L
        const val PAGE_REVEAL_FALLBACK_MS = 400L
        const val MISSING = mihon.feature.novels.NovelContent.MISSING
        const val SPEECH_WPM = 160.0
        const val VOICE_TRIES = 10
        const val VOICE_WAIT = 300L
        const val RESTART_DELAY = 400L
        const val SEARCH_DEBOUNCE = 350L
        const val SEARCH_PARALLEL = 3
    }
}
