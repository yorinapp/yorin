package mihon.feature.novels.reader

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ActivityInfo
import android.content.res.Configuration
import android.os.BatteryManager
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.KeyEvent
import android.view.WindowManager
import android.webkit.WebView
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.ContextCompat
import androidx.core.net.toUri
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.lifecycleScope
import eu.kanade.tachiyomi.ui.base.activity.BaseActivity
import eu.kanade.tachiyomi.ui.webview.WebViewActivity
import eu.kanade.tachiyomi.util.view.setComposeContent
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import mihon.app.di.appGraph
import mihon.core.metro.metroGraph
import mihon.feature.habits.ReadingLockGate
import mihon.feature.novels.runtime.NovelRuntimeException
import mihon.feature.novels.ui.webViewUserAgent
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.ArrowBack
import mihon.icons.materialsymbols.rounded.Close
import mihon.icons.materialsymbols.rounded.Error
import mihon.icons.materialsymbols.rounded.Public
import mihon.icons.materialsymbols.rounded.Refresh
import mihon.icons.materialsymbols.roundedfilled.Pause
import mihon.icons.materialsymbols.roundedfilled.PlayArrow
import tachiyomi.core.common.i18n.stringResource
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.screens.EmptyScreen
import tachiyomi.presentation.core.screens.EmptyScreenAction
import tachiyomi.presentation.core.util.GamepadMaps
import tachiyomi.presentation.core.util.isFromGamepad
import tachiyomi.presentation.core.util.tvFocusOnEnter
import yorin.designsystem.theme.LocalDeviceCapabilities
import mihon.app.di.FeatureRuntimeGraph as AppGraph

fun interface BookReaderTvHudRenderer {
    @Composable
    fun Render(
        visible: Boolean,
        model: NovelReaderModel,
        onContents: () -> Unit,
        onTextSize: () -> Unit,
        onTheme: () -> Unit,
        onReadAloud: () -> Unit,
    )
}

/** The novel reader: the shared web reader with Compose chrome around it (docs/NOVELS_PLAN.md, "Reader"). */
class NovelReaderActivity : BaseActivity() {

    private val graph: AppGraph by lazy { metroGraph() }
    private var model: NovelReaderModel? = null
    private var pdf: NovelPdfModel? = null
    private var webView: WebView? = null
    private val isTv get() = graph.deviceCapabilities.isDpad
    override val gamepadMap = GamepadMaps.READER
    private var readingLocked by mutableStateOf(false)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        WindowCompat.setDecorFitsSystemWindows(window, false)
        val novelId = intent.getLongExtra(EXTRA_NOVEL, -1)
        paintWindowWithReaderBackground(novelId)
        val chapterId = intent.getLongExtra(EXTRA_CHAPTER, -1)
        if (novelId < 0) {
            finish()
            return
        }
        lifecycleScope.launch {
            val novel = graph.novelRepository.getById(novelId)
            if (novel != null && graph.novelFiles.isPdf(novel)) {
                startPdf(novelId, chapterId)
            } else {
                startText(novelId, chapterId)
            }
        }
    }

    /** The window shows the reader's colour from the first frame, before the book is read from the database. */
    private fun paintWindowWithReaderBackground(novelId: Long) {
        val dark =
            resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
        val colours = graph.novelPreferences.readerSettings(novelId).colours(dark)
        window.setBackgroundDrawable(android.graphics.drawable.ColorDrawable(colours.background.toInt()))
    }

    /** A PDF: pages drawn by `PdfRenderer`, no web reader. */
    private fun startPdf(novelId: Long, chapterId: Long) {
        val reader = NovelPdfModel(graph, novelId, chapterId, lifecycleScope)
        pdf = reader
        reader.start(
            missing = stringResource(MR.strings.novels_pdf_missing),
            damaged = stringResource(MR.strings.novels_pdf_damaged),
            protected = stringResource(MR.strings.novels_pdf_protected),
        )
        setComposeContent {
            NovelPdfReaderScreen(reader, locked = readingLocked, onBack = { finish() })
            ReadingLockGate(
                chapterKey = chapterId,
                onClose = { finish() },
                onLockedChanged = { readingLocked = it },
            )
        }
    }

    private fun startText(novelId: Long, chapterId: Long) {
        val reader = NovelReaderModel(
            graph,
            novelId,
            chapterId,
            lifecycleScope,
            context = this,
            send = { webView?.sendToReader(it) },
            evaluate = { script, result -> webView?.evaluateJavascript(script, result) ?: result(null) },
        )
        model = reader
        reader.contentsTab = intent.getIntExtra(EXTRA_TAB, -1).takeIf { it >= 0 }
        val server = NovelResourceServer(
            context = this,
            client = graph.networkHelper.client,
            book = { reader.book },
            novelId = { novelId },
            site = { reader.site },
            customFont = { reader.customFontFile() },
        )
        val dark =
            resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
        val reduceMotion = Settings.Global.getFloat(contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f
        reader.start(dark, reduceMotion)
        val bridge = NovelHostBridge(reader::onMessage)

        setComposeContent {
            val highlightLabel = stringResource(MR.strings.novels_highlight)
            val view = remember {
                createReaderWebView(this, server, bridge, highlightLabel, reader::highlightSelection)
                    .also { webView = it }
            }
            DisposableEffect(Unit) {
                onDispose {
                    webView = null
                    view.destroy()
                }
            }
            NovelReaderScreen(reader, view, locked = readingLocked, onBack = { finish() })
            ReadingLockGate(
                chapterKey = reader.chapter?.id,
                onClose = { finish() },
                onLockedChanged = { readingLocked = it },
            )
        }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        model?.appearanceChanged(
            newConfig.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES,
        )
    }

    override fun onStop() {
        super.onStop()
        model?.stop()
        pdf?.flush()
    }

    override fun onDestroy() {
        model?.release()
        pdf?.close()
        super.onDestroy()
    }

    // Ahead of the web view, which would scroll by itself or hand the keys to the page (it turns only when paged).
    override fun dispatchMappedKeyEvent(event: KeyEvent): Boolean {
        if (!readingLocked) {
            val reader = model
            if (reader != null && reader.isPageActive()) {
                val reading = if (isTv) webView != null && currentFocus === webView else event.isFromGamepad()
                if (reading && remoteKey(reader, event)) return true
            }
            val pdfModel = pdf
            if (pdfModel != null && !isTv && pdfModel.book != null && pdfModel.total > 0 && !pdfModel.chromeVisible &&
                pdfModel.sheet == NovelPdfModel.Sheet.NONE && event.isFromGamepad() &&
                pdfGamepadKey(pdfModel, event)
            ) {
                return true
            }
        }
        return super.dispatchMappedKeyEvent(event)
    }

    private fun pdfGamepadKey(pdfModel: NovelPdfModel, event: KeyEvent): Boolean {
        if (event.action == KeyEvent.ACTION_UP && event.isCanceled) return true
        val down = event.action == KeyEvent.ACTION_DOWN
        when (event.keyCode) {
            KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER, KeyEvent.KEYCODE_NUMPAD_ENTER,
            KeyEvent.KEYCODE_BUTTON_A, KeyEvent.KEYCODE_MENU,
            -> if (!down) pdfModel.chromeVisible = true
            KeyEvent.KEYCODE_DPAD_LEFT, KeyEvent.KEYCODE_PAGE_UP, KeyEvent.KEYCODE_CHANNEL_DOWN,
            -> if (down) pdfModel.turn(forward = false)
            KeyEvent.KEYCODE_DPAD_RIGHT, KeyEvent.KEYCODE_PAGE_DOWN, KeyEvent.KEYCODE_CHANNEL_UP,
            -> if (down) pdfModel.turn(forward = true)
            else -> return false
        }
        return true
    }

    /** The remote on the page: OK or Menu shows the bars, arrows turn, CH± change chapter, play/pause reads aloud. */
    private fun remoteKey(reader: NovelReaderModel, event: KeyEvent): Boolean {
        if (event.action == KeyEvent.ACTION_UP && event.isCanceled) return true
        val down = event.action == KeyEvent.ACTION_DOWN
        when (event.keyCode) {
            KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER, KeyEvent.KEYCODE_NUMPAD_ENTER,
            KeyEvent.KEYCODE_BUTTON_A, KeyEvent.KEYCODE_MENU,
            ->
                // On release: the bars' first button takes focus at once and must not get this key's release.
                if (!down) reader.chromeVisible = true
            KeyEvent.KEYCODE_DPAD_LEFT, KeyEvent.KEYCODE_DPAD_UP, KeyEvent.KEYCODE_PAGE_UP,
            -> if (down) reader.pageTurn(forward = false)
            KeyEvent.KEYCODE_DPAD_RIGHT, KeyEvent.KEYCODE_DPAD_DOWN, KeyEvent.KEYCODE_PAGE_DOWN,
            -> if (down) reader.pageTurn(forward = true)
            KeyEvent.KEYCODE_CHANNEL_UP, KeyEvent.KEYCODE_MEDIA_NEXT,
            -> if (down && event.repeatCount == 0) reader.open(reader.index + 1)
            KeyEvent.KEYCODE_CHANNEL_DOWN, KeyEvent.KEYCODE_MEDIA_PREVIOUS,
            -> if (down && event.repeatCount == 0) reader.open(reader.index - 1)
            KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE -> if (down && event.repeatCount == 0) {
                when (reader.speech) {
                    NovelReaderModel.Speech.OFF -> reader.startSpeech()
                    NovelReaderModel.Speech.PLAYING -> reader.pauseSpeech()
                    NovelReaderModel.Speech.PAUSED -> reader.resumeSpeech()
                }
            }
            KeyEvent.KEYCODE_MEDIA_PLAY -> if (down && event.repeatCount == 0) {
                when (reader.speech) {
                    NovelReaderModel.Speech.OFF -> reader.startSpeech()
                    NovelReaderModel.Speech.PAUSED -> reader.resumeSpeech()
                    NovelReaderModel.Speech.PLAYING -> Unit
                }
            }
            KeyEvent.KEYCODE_MEDIA_PAUSE -> if (down && event.repeatCount == 0) {
                if (reader.speech == NovelReaderModel.Speech.PLAYING) reader.pauseSpeech()
            }
            KeyEvent.KEYCODE_MEDIA_STOP -> if (down && event.repeatCount == 0) {
                if (reader.speech != NovelReaderModel.Speech.OFF) reader.stopSpeech()
            }
            else -> return false
        }
        return true
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        if (readingLocked) return super.onKeyDown(keyCode, event)
        val sheet = pdf
        if (sheet != null && sheet.handlesVolumeKeys() &&
            (keyCode == KeyEvent.KEYCODE_VOLUME_UP || keyCode == KeyEvent.KEYCODE_VOLUME_DOWN)
        ) {
            sheet.turn(forward = keyCode == KeyEvent.KEYCODE_VOLUME_DOWN)
            return true
        }
        val reader = model
        if (reader != null && reader.settings.volumeKeys && !reader.chromeVisible &&
            (keyCode == KeyEvent.KEYCODE_VOLUME_UP || keyCode == KeyEvent.KEYCODE_VOLUME_DOWN)
        ) {
            reader.pageTurn(forward = keyCode == KeyEvent.KEYCODE_VOLUME_DOWN)
            return true
        }
        return super.onKeyDown(keyCode, event)
    }

    // The volume key's key-up would otherwise change the volume.
    override fun onKeyUp(keyCode: Int, event: KeyEvent): Boolean {
        if (readingLocked) return super.onKeyUp(keyCode, event)
        if (pdf?.handlesVolumeKeys() == true &&
            (keyCode == KeyEvent.KEYCODE_VOLUME_UP || keyCode == KeyEvent.KEYCODE_VOLUME_DOWN)
        ) {
            return true
        }
        if (model?.settings?.volumeKeys == true && model?.chromeVisible == false &&
            (keyCode == KeyEvent.KEYCODE_VOLUME_UP || keyCode == KeyEvent.KEYCODE_VOLUME_DOWN)
        ) {
            return true
        }
        return super.onKeyUp(keyCode, event)
    }

    companion object {
        private const val EXTRA_NOVEL = "novel"
        private const val EXTRA_CHAPTER = "chapter"
        private const val EXTRA_TAB = "tab"

        /** [sheetTab] opens the Contents sheet on that tab (0 contents, 1 bookmarks, 2 highlights). */
        fun intent(context: Context, novelId: Long, chapterId: Long, sheetTab: Int = -1) =
            Intent(context, NovelReaderActivity::class.java)
                .putExtra(EXTRA_NOVEL, novelId)
                .putExtra(EXTRA_CHAPTER, chapterId)
                .putExtra(EXTRA_TAB, sheetTab)
    }
}

private fun NovelReaderModel.isPageActive(): Boolean =
    !chromeVisible && !searchOpen && !finishedBook && !loading && failure == null &&
        contentsTab == null && quickTab == null && !settingsOpen && !speechFailed && pendingLink == null

@Composable
private fun NovelReaderScreen(model: NovelReaderModel, webView: WebView, locked: Boolean, onBack: () -> Unit) {
    val context = LocalContext.current
    val settings = model.settings
    // TV-BA/TV-BY: audio-only TTS shouldn't block Ambient Mode on TV, and static reading releases wake lock after idle.
    val isTv = LocalDeviceCapabilities.current.isDpad
    var tvAwake by remember { mutableStateOf(true) }
    LaunchedEffect(isTv, settings.keepAwake, model.index, model.page, model.progression) {
        if (!isTv || !settings.keepAwake) return@LaunchedEffect
        tvAwake = true
        delay(10 * 60_000L)
        tvAwake = false
    }
    val keepOn = if (isTv) {
        model.autoRunning || (settings.keepAwake && tvAwake)
    } else {
        settings.keepAwake || model.speech == NovelReaderModel.Speech.PLAYING || model.autoRunning
    }
    val activity = context as? android.app.Activity
    DisposableEffect(keepOn) {
        if (keepOn) activity?.window?.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        onDispose { activity?.window?.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON) }
    }

    val dark = androidx.compose.foundation.isSystemInDarkTheme()
    val colours = settings.colours(dark)
    val background = Color(colours.background)
    val text = Color(colours.text)
    var translateSheet by remember { mutableStateOf(false) }
    var rotationLocked by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    var fullScreen by remember { mutableStateOf(false) }
    DisposableEffect(fullScreen) {
        val controller = activity?.window?.let { WindowCompat.getInsetsController(it, it.decorView) }
        if (fullScreen) {
            controller?.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            controller?.hide(WindowInsetsCompat.Type.systemBars())
        } else {
            controller?.show(WindowInsetsCompat.Type.systemBars())
        }
        onDispose { controller?.show(WindowInsetsCompat.Type.systemBars()) }
    }
    LaunchedEffect(dark) { model.appearanceChanged(dark) }
    val paged = settings.string("mode") == "paged"
    DisposableEffect(paged, webView) {
        val undo = if (paged) webView.excludeSwipeEdges() else ({})
        onDispose(undo)
    }
    val battery = rememberBattery(context)
    LaunchedEffect(battery) { model.batteryChanged(battery?.let { it / 100.0 }) }
    LaunchedEffect(colours) {
        webView.setBackgroundColor(colours.background.toInt())
        activity?.window?.let { window ->
            // The system bars take the page colour, so no strip of the app's own theme shows under the page.
            @Suppress("DEPRECATION")
            window.navigationBarColor = colours.background.toInt()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) window.isNavigationBarContrastEnforced = false
            WindowCompat.getInsetsController(window, window.decorView).apply {
                isAppearanceLightStatusBars = !colours.dark
                isAppearanceLightNavigationBars = !colours.dark
            }
        }
    }
    BackHandler(enabled = model.searchOpen) { model.closeSearch() }
    BackHandler(enabled = model.chromeVisible && !model.searchOpen) { model.chromeVisible = false }
    val pageFocus = isTv && !locked && model.isPageActive()
    // On TV the page holds focus whenever nothing covers it, so the remote reads (NovelReaderActivity.remoteKey).
    LaunchedEffect(pageFocus) {
        if (pageFocus) webView.requestFocus()
    }

    Box(
        Modifier
            .fillMaxSize()
            .background(background)
            .onKeyEvent { event ->
                if (event.key != Key.Menu || !model.chromeVisible) return@onKeyEvent false
                if (event.type == KeyEventType.KeyUp && !event.nativeKeyEvent.isCanceled) model.chromeVisible = false
                true
            },
    ) {
        Column(Modifier.fillMaxSize().systemBarsPadding()) {
            AndroidView(
                factory = { webView },
                modifier = Modifier
                    .weight(1f)
                    .fillMaxWidth()
                    .alpha(if (model.pageShown) 1f else 0f)
                    // Off the D-pad's path while covered, or Down from the top bar would land in the page.
                    .focusProperties { canFocus = !isTv || pageFocus },
            )
            if (model.speech != NovelReaderModel.Speech.OFF && !model.chromeVisible) MiniPlayer(model, text)
        }

        if (!model.chromeVisible && model.failure == null && settings.string("status") == "none") {
            Box(
                Modifier
                    .align(Alignment.BottomStart)
                    .fillMaxWidth(model.progression.toFloat().coerceIn(0f, 1f))
                    .height(2.dp)
                    .background(text.copy(alpha = 0.45f)),
            )
        }
        if (model.loading) CircularProgressIndicator(Modifier.align(Alignment.Center), color = text)
        model.failure?.let { error ->
            Box(Modifier.fillMaxSize().background(background).systemBarsPadding()) {
                ChapterError(model, error)
                IconButton(onClick = onBack, modifier = Modifier.size(48.dp)) {
                    Icon(MaterialSymbols.Rounded.ArrowBack, stringResource(MR.strings.action_close), tint = text)
                }
            }
        }

        val tvBookHud = remember(context) { context.appGraph.bookReaderTvHudRenderer }
        if (tvBookHud != null) {
            tvBookHud.Render(
                visible = model.chromeVisible,
                model = model,
                onContents = { model.contentsTab = 0 },
                onTextSize = { model.quickTab = 1 },
                onTheme = { model.quickTab = 0 },
                onReadAloud = { model.startSpeech() },
            )
        } else {
            NovelReaderBars(
                visible = model.chromeVisible,
                model = model,
                rotationLocked = rotationLocked,
                actions = NovelBarActions(
                    onBack = onBack,
                    onContents = { model.contentsTab = 0 },
                    onSearch = model::openSearch,
                    onQuick = { model.quickTab = it },
                    onSettings = { model.settingsOpen = true },
                    onFullScreen = { fullScreen = !fullScreen },
                    onBookDetails = onBack,
                    onOpenInWebView = if (model.canOpenInWebView) {
                        {
                            scope.launch {
                                model.chapterWebUrl()?.let {
                                    context.startActivity(
                                        WebViewActivity.newIntent(context, it, null, model.novel?.title),
                                    )
                                }
                            }
                        }
                    } else {
                        null
                    },
                    onTranslate = { translateSheet = true },
                    onToggleRotation = {
                        rotationLocked = !rotationLocked
                        activity?.requestedOrientation = if (rotationLocked) {
                            ActivityInfo.SCREEN_ORIENTATION_LOCKED
                        } else {
                            ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
                        }
                    },
                ),
            )
        }
        NovelTranslationBanner(
            model,
            Modifier.align(Alignment.TopCenter).systemBarsPadding().background(background.copy(alpha = 0.92f)),
        )
        if (model.searchOpen) NovelSearchPanel(model, background, text)
        if (model.finishedBook && !model.searchOpen) {
            NovelEndCard(model, background, text, onBack = onBack, onDismiss = model::dismissEnd)
        }
    }

    if (model.settingsOpen) NovelReaderSettingsSheet(model = model, onDismiss = { model.settingsOpen = false })
    if (translateSheet) NovelTranslateSheet(model, onDismiss = { translateSheet = false })
    model.quickTab?.let { tab ->
        NovelQuickSettings(
            model = model,
            initialTab = tab,
            onAllSettings = {
                model.quickTab = null
                model.settingsOpen = true
            },
            onDismiss = { model.quickTab = null },
        )
    }
    model.contentsTab?.let { NovelContentsSheet(model, it) { model.contentsTab = null } }
    if (model.speechFailed) {
        AlertDialog(
            onDismissRequest = { model.dismissSpeechError() },
            modifier = Modifier.tvFocusOnEnter(),
            text = { Text(stringResource(MR.strings.novels_rs_tts_failed)) },
            confirmButton = {
                TextButton(onClick = { model.dismissSpeechError() }) { Text(stringResource(MR.strings.action_ok)) }
            },
        )
    }
    model.pendingLink?.let { link ->
        AlertDialog(
            onDismissRequest = { model.pendingLink = null },
            modifier = Modifier.tvFocusOnEnter(),
            title = { Text(stringResource(MR.strings.novels_open_link_title)) },
            text = { Text(link, maxLines = 4, overflow = TextOverflow.Ellipsis) },
            confirmButton = {
                TextButton(
                    onClick = {
                        model.pendingLink = null
                        runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, link.toUri())) }
                    },
                ) { Text(stringResource(MR.strings.novels_open_link)) }
            },
            dismissButton = {
                TextButton(onClick = { model.pendingLink = null }) { Text(stringResource(MR.strings.action_cancel)) }
            },
        )
    }
}

@Composable
private fun rememberBattery(context: Context): Int? {
    var level by remember { mutableStateOf<Int?>(null) }
    DisposableEffect(context) {
        fun read(intent: Intent?) {
            val value = intent?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
            val scale = intent?.getIntExtra(BatteryManager.EXTRA_SCALE, 100) ?: 100
            if (value >= 0 && scale > 0) level = value * 100 / scale
        }
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) = read(intent)
        }
        read(
            ContextCompat.registerReceiver(
                context,
                receiver,
                IntentFilter(Intent.ACTION_BATTERY_CHANGED),
                ContextCompat.RECEIVER_NOT_EXPORTED,
            ),
        )
        onDispose { context.unregisterReceiver(receiver) }
    }
    return level
}

/** Play or pause, the sentence being read and Stop, above the status line while reading aloud. */
@Composable
private fun MiniPlayer(model: NovelReaderModel, text: Color) {
    val playing = model.speech == NovelReaderModel.Speech.PLAYING
    Row(
        modifier = Modifier.fillMaxWidth().background(text.copy(alpha = 0.08f)).padding(horizontal = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        IconButton(
            onClick = { if (playing) model.pauseSpeech() else model.resumeSpeech() },
            modifier = Modifier.size(48.dp),
        ) {
            Icon(
                if (playing) MaterialSymbols.RoundedFilled.Pause else MaterialSymbols.RoundedFilled.PlayArrow,
                stringResource(if (playing) MR.strings.novels_rs_listen_pause else MR.strings.novels_rs_listen_play),
                tint = text,
            )
        }
        Text(
            text = model.spokenText.orEmpty(),
            color = text,
            style = MaterialTheme.typography.bodySmall,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        IconButton(onClick = model::stopSpeech, modifier = Modifier.size(48.dp)) {
            Icon(MaterialSymbols.Rounded.Close, stringResource(MR.strings.novels_rs_listen_stop), tint = text)
        }
    }
}

/**
 * A failed chapter load: the message, Retry and, for a browser check, "Open in web view" on the plugin's site. A
 * check is never solved for the user; coming back from the web view tells the plugin and loads the chapter again.
 */
@Composable
private fun ChapterError(model: NovelReaderModel, error: Throwable) {
    val context = LocalContext.current
    var pendingHost by rememberSaveable { mutableStateOf<String?>(null) }
    // An event effect, not a resume effect: setting the host must not fire it before the web view opens.
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
        pendingHost?.let { host ->
            pendingHost = null
            model.challengePassed(host, context.webViewUserAgent())
        }
    }
    val checkUrl = (error as? NovelRuntimeException.Challenge)?.let { it.url ?: model.site }?.takeIf { it.isNotBlank() }
    EmptyScreen(
        message = error.message?.takeIf { it.isNotBlank() } ?: stringResource(MR.strings.media_error_generic),
        modifier = Modifier.tvFocusOnEnter(),
        icon = MaterialSymbols.Rounded.Error,
        actions = listOfNotNull(
            checkUrl?.let { url ->
                EmptyScreenAction(MR.strings.action_open_in_web_view, MaterialSymbols.Rounded.Public) {
                    pendingHost = runCatching { java.net.URI(url).host }.getOrNull().orEmpty()
                    context.startActivity(WebViewActivity.newIntent(context, url, null, model.novel?.title))
                }
            },
            EmptyScreenAction(MR.strings.action_retry, MaterialSymbols.Rounded.Refresh, model::retry),
        ),
    )
}
