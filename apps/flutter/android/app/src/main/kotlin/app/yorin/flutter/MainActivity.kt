package app.yorin.flutter

import android.annotation.TargetApi
import android.app.PictureInPictureParams
import android.app.UiModeManager
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.OpenableColumns
import android.os.PowerManager
import android.os.StatFs
import android.provider.Settings
import android.speech.RecognizerIntent
import android.util.Base64
import android.util.Rational
import android.webkit.CookieManager
import android.webkit.WebStorage
import android.webkit.WebView
import android.view.WindowManager
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** A FragmentActivity so local_auth can show the biometric prompt. */
class MainActivity : FlutterFragmentActivity() {
    private var pipChannel: MethodChannel? = null
    private val legacyDownloads by lazy { LegacyMediaDownloads(applicationContext) }
    private var autoPip = false
    private var pipAspect = 16.0 / 9.0

    override fun onCreate(savedInstanceState: Bundle?) {
        // Before super: app_links reads the launch intent when the engine attaches.
        intent?.let { intent = deepLinked(openedFileAsPath(it)) }
        super.onCreate(savedInstanceState)
        drawEdgeToEdge()
    }

    /**
     * The app draws behind both system bars, as on iOS: transparent bars, no contrast scrim. Flutter's activity
     * paints a 25 % black status bar by default, and some skins (MIUI/HyperOS) add their own scrim unless the
     * contrast enforcement is off. The icons' brightness comes from Dart (`appSystemBarStyle`).
     */
    private fun drawEdgeToEdge() {
        WindowCompat.setDecorFitsSystemWindows(window, false)
        @Suppress("DEPRECATION")
        window.statusBarColor = Color.TRANSPARENT
        @Suppress("DEPRECATION")
        window.navigationBarColor = Color.TRANSPARENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.isStatusBarContrastEnforced = false
            window.isNavigationBarContrastEnforced = false
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(deepLinked(openedFileAsPath(intent)))
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, PLATFORM_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "isTelevision" -> result.success(isTelevision())
                // TV Search's mic (native TvSearch.kt): the system recogniser, hidden when the device has none.
                "voiceSearchAvailable" -> result.success(speechIntent().resolveActivity(packageManager) != null)
                "voiceSearch" -> listenForSpeech(result)
                // The WebView's cookies for a URL, HttpOnly ones included (the Cloudflare hand-off).
                "cookies" -> result.success(android.webkit.CookieManager.getInstance().getCookie(call.argument<String>("url") ?: ""))
                // Native Settings > Advanced > Background activity: exempt the app from battery optimization.
                "ignoringBatteryOptimizations" ->
                    result.success(getSystemService(PowerManager::class.java).isIgnoringBatteryOptimizations(packageName))
                "requestIgnoreBatteryOptimizations" -> result.success(
                    try {
                        @Suppress("BatteryLife")
                        startActivity(
                            Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$packageName"))
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                        )
                        true
                    } catch (error: Exception) {
                        false
                    },
                )
                // Native Settings > Security > Secure screen (`Window.setSecureScreen`): FLAG_SECURE blocks screenshots and
                // recordings and blanks the Recents thumbnail.
                // Native Settings > Advanced > Clear WebView data: the same calls, then the `app_webview` folder.
                "clearWebViewData" -> {
                    try {
                        WebView(this).run {
                            clearCache(true)
                            clearFormData()
                            clearHistory()
                            clearSslPreferences()
                            destroy()
                        }
                        WebStorage.getInstance().deleteAllData()
                        Thread {
                            applicationInfo?.dataDir?.let { File("$it/app_webview/").deleteRecursively() }
                            runOnUiThread { result.success(true) }
                        }.start()
                    } catch (e: Throwable) {
                        result.success(false)
                    }
                }
                // Native Settings > Advanced > Clear cookies: the WebView shares the sources' jar there, so its cookies go too.
                "clearWebViewCookies" -> {
                    CookieManager.getInstance().removeAllCookies { CookieManager.getInstance().flush() }
                    result.success(null)
                }
                // Native Settings > Advanced > Manage notifications (`Settings.ACTION_APP_NOTIFICATION_SETTINGS`).
                "openNotificationSettings" -> {
                    try {
                        startActivity(
                            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                        )
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                // The certificate authorities the user installed (Settings > Security), as DER, for Dart's HttpClient
                // (which does not read network_security_config.xml). Only `user:` entries; the system ones Dart has.
                "userCertificates" -> {
                    try {
                        val store = KeyStore.getInstance("AndroidCAStore").apply { load(null) }
                        val der = store.aliases().toList()
                            .filter { it.startsWith("user:") }
                            .mapNotNull { store.getCertificate(it)?.encoded }
                        result.success(der)
                    } catch (e: Exception) {
                        result.success(emptyList<ByteArray>())
                    }
                }
                // Onboarding's "Install apps permission" (extensions install as apps): state, and the system page for it.
                "canRequestPackageInstalls" ->
                    result.success(Build.VERSION.SDK_INT < Build.VERSION_CODES.O || packageManager.canRequestPackageInstalls())
                "openInstallSettings" -> result.success(
                    try {
                        startActivity(
                            Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName"))
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                        )
                        true
                    } catch (error: Exception) {
                        false
                    },
                )
                "setSecureScreen" -> {
                    if (call.argument<Boolean>("enabled") == true) {
                        window.setFlags(WindowManager.LayoutParams.FLAG_SECURE, WindowManager.LayoutParams.FLAG_SECURE)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        // Free space for the torrent cache and downloads (Dart `ChannelFreeSpace`).
        MethodChannel(messenger, STORAGE_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "freeBytes" -> result.success(StatFs(filesDir.absolutePath).availableBytes)
                else -> result.notImplemented()
            }
        }
        // The cookies of the Novel Updates / NovelList login page (Dart `ChannelNovelWebCookies`): the WebView's
        // CookieManager answers with the HttpOnly session cookies that `document.cookie` cannot see.
        MethodChannel(messenger, WEB_COOKIES_CHANNEL).setMethodCallHandler { call, result ->
            val manager = CookieManager.getInstance()
            when (call.method) {
                "header" -> result.success(call.argument<String>("url")?.let { manager.getCookie(it) })
                "clear" -> {
                    val host = call.argument<String>("host")
                    if (host == null) {
                        result.success(null)
                    } else {
                        for (site in listOf(host, "www.$host")) {
                            val url = "https://$site/"
                            val names = manager.getCookie(url)?.split(";")?.map { it.substringBefore("=").trim() } ?: emptyList()
                            for (name in names.filter { it.isNotEmpty() }) {
                                for (domain in listOf("", "; Domain=$host", "; Domain=.$host", "; Domain=www.$host")) {
                                    manager.setCookie(url, "$name=; Max-Age=0; Path=/$domain")
                                }
                            }
                        }
                        manager.flush()
                        result.success(null)
                    }
                }
                else -> result.notImplemented()
            }
        }
        // The one-time import from the native Android app: values it encrypted with its Keystore key
        // (`MediaSettingsStore.AndroidKeystoreSecretCipher`). Only decrypts; never creates a key.
        MethodChannel(messenger, LEGACY_IMPORT_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "decryptKeystore" -> {
                    val alias = call.argument<String>("alias")
                    val data = call.argument<String>("data")
                    result.success(if (alias == null || data == null) null else decryptKeystore(alias, data))
                }
                // The old app's downloaded episodes, for the background conversion (LegacyMediaDownloads.kt).
                "mediaDownloadsList", "mediaDownloadsExport", "mediaDownloadsRemove", "freeBytes" ->
                    legacyDownloads.handle(call, result)
                else -> result.notImplemented()
            }
        }
        // The home screen icon picker (Dart `ChannelAppIconPort`): activity-aliases, see AppIconChannel.kt.
        AppIconChannel.attach(applicationContext, MethodChannel(messenger, APP_ICON_CHANNEL))
        // Saved reader pages go to Pictures/Yorin (Dart `PluginReaderPlatform.savePageNamed`).
        PhotosChannel.attach(applicationContext, MethodChannel(messenger, PHOTOS_CHANNEL))
        // Picture in Picture (Dart `ChannelPictureInPicture`).
        pipChannel = MethodChannel(messenger, PIP_CHANNEL).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "isAvailable" -> result.success(pipAvailable())
                    "enter" -> {
                        pipAspect = call.argument<Double>("aspectRatio") ?: pipAspect
                        result.success(enterPip())
                    }
                    "setAutomatic" -> {
                        autoPip = call.argument<Boolean>("on") ?: false
                        pipAspect = call.argument<Double>("aspectRatio") ?: pipAspect
                        applyPipParams()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
        // Background audio with the lock-screen and notification controls (Dart `ChannelBackgroundPlayback`).
        PlaybackBridge.attach(applicationContext, MethodChannel(messenger, BACKGROUND_CHANNEL))
        // The Updates widgets' data (Dart `UpdatesWidgetSync`), see tachiyomi/presentation/widget/UpdatesWidgets.kt.
        tachiyomi.presentation.widget.UpdatesWidgetData.attach(applicationContext, MethodChannel(messenger, "app.yorin/widgets"))
        // The one-time copy of the downloads and local source out of the folder the native app was given (SafStorage.kt).
        SafStorage.attach(applicationContext, MethodChannel(messenger, "app.yorin/saf_storage"))
        // The download foreground service and its notification (Dart `DownloadServiceBridge`), see DownloadBridge.kt.
        DownloadBridge.attach(applicationContext, MethodChannel(messenger, "app.yorin/download_service"))
        // Account sign-in in a Custom Tab (Dart `channelWebAuthenticate`), see WebAuth.kt.
        WebAuth.attach(this, MethodChannel(messenger, WEB_AUTH_CHANNEL))
        // Folder sync in an Android document tree, the native app's folder (see SyncFolderChannel.kt).
        SyncFolderChannel.attach(this, MethodChannel(messenger, SYNC_FOLDER_CHANNEL))
    }

    private var pendingSpeech: MethodChannel.Result? = null

    private fun speechIntent() = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
        .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)

    /** Answers the first phrase the recogniser heard, or null when it was cancelled or heard nothing. */
    private fun listenForSpeech(result: MethodChannel.Result) {
        if (pendingSpeech != null) return result.success(null)
        pendingSpeech = result
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(speechIntent(), SPEECH_REQUEST)
        } catch (_: Exception) {
            pendingSpeech = null
            result.success(null)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == SPEECH_REQUEST) {
            val spoken = data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull()?.takeIf { it.isNotBlank() }
            pendingSpeech?.success(spoken)
            pendingSpeech = null
            return
        }
        if (SyncFolderChannel.onActivityResult(requestCode, resultCode, data)) return
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onPause() {
        super.onPause()
        WebAuth.hostPaused()
    }

    override fun onResume() {
        super.onResume()
        WebAuth.hostResumed()
    }

    override fun onDestroy() {
        if (isFinishing) PlaybackBridge.stop(applicationContext)
        super.onDestroy()
    }

    /** A TV by its UI mode, or by the leanback feature (some boxes report a normal UI mode). */
    private fun isTelevision(): Boolean {
        val uiMode = getSystemService(UiModeManager::class.java)?.currentModeType
        return uiMode == Configuration.UI_MODE_TYPE_TELEVISION ||
            packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)
    }

    // MARK: Opened files

    /**
     * A backup opened from a file manager or another app ("Open backup files", as the native app's MainActivity
     * registers it) arrives as a `content://` URI Dart can't read: it is copied to `cache/opened/<name>` and the
     * intent carries that file's URI instead, which `parseExternalLink` turns into a restore. Anything else, or a
     * copy that fails, passes through unchanged.
     */
    private fun openedFileAsPath(intent: Intent): Intent {
        val uri = intent.data ?: return intent
        if (intent.action != Intent.ACTION_VIEW || uri.scheme != "content") return intent
        return try {
            val name = displayName(uri) ?: uri.lastPathSegment ?: return intent
            if (!OPENED_EXTENSIONS.any { name.lowercase().endsWith(".$it") }) return intent
            val folder = File(cacheDir, "opened").apply { mkdirs() }
            val file = File(folder, name.replace('/', '_'))
            contentResolver.openInputStream(uri)?.use { input ->
                file.outputStream().use { output -> input.copyTo(output) }
            } ?: return intent
            Intent(intent).setData(Uri.fromFile(file))
        } catch (error: Exception) {
            intent
        }
    }

    /** Search and settings intents (see [DeepLinks]) become a link Dart opens; others pass through. */
    private fun deepLinked(intent: Intent): Intent {
        val scheme = packageManager.getApplicationInfo(packageName, PackageManager.GET_META_DATA)
            .metaData?.getString("app.yorin.URL_SCHEME") ?: return intent
        return DeepLinks.translate(intent, scheme)
    }

    private fun displayName(uri: Uri): String? =
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) cursor.getString(0) else null
        }

    // MARK: Legacy import

    private fun decryptKeystore(alias: String, data: String): String? = try {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val key: SecretKey? = (store.getEntry(alias, null) as? KeyStore.SecretKeyEntry)?.secretKey
        if (key == null) {
            null
        } else {
            val bytes = Base64.decode(data, Base64.DEFAULT)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, bytes, 0, 12))
            String(cipher.doFinal(bytes, 12, bytes.size - 12), Charsets.UTF_8)
        }
    } catch (error: Exception) {
        null
    }

    // MARK: Picture in Picture

    private fun pipAvailable(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE) &&
            !isTelevision()

    @TargetApi(Build.VERSION_CODES.O)
    private fun pipParams(): PictureInPictureParams? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return null
        val ratio = pipAspect.coerceIn(100.0 / 239.0, 2.39)
        val builder = PictureInPictureParams.Builder().setAspectRatio(Rational((ratio * 1000).toInt(), 1000))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) builder.setAutoEnterEnabled(autoPip)
        return builder.build()
    }

    @TargetApi(Build.VERSION_CODES.O)
    private fun applyPipParams() {
        if (!pipAvailable()) return
        val params = pipParams() ?: return
        try {
            setPictureInPictureParams(params)
        } catch (error: IllegalStateException) {
            // Not resumed; the next call sets them.
        }
    }

    @TargetApi(Build.VERSION_CODES.O)
    private fun enterPip(): Boolean {
        if (!pipAvailable()) return false
        val params = pipParams() ?: return false
        return try {
            enterPictureInPictureMode(params)
        } catch (error: IllegalStateException) {
            false
        }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        // Android 12 and later enter by themselves (setAutoEnterEnabled).
        if (autoPip && Build.VERSION.SDK_INT < Build.VERSION_CODES.S) enterPip()
    }

    @TargetApi(Build.VERSION_CODES.O)
    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        pipChannel?.invokeMethod("changed", mapOf("active" to isInPictureInPictureMode))
    }

    private companion object {
        const val PLATFORM_CHANNEL = "yorin/platform"
        const val SPEECH_REQUEST = 7410
        const val STORAGE_CHANNEL = "app.yorin/storage"
        const val WEB_COOKIES_CHANNEL = "app.yorin/web_cookies"
        const val LEGACY_IMPORT_CHANNEL = "app.yorin/legacy_import"
        /** Opened files copied for Dart (`backupExtensions` in external_links.dart). */
        private val OPENED_EXTENSIONS = listOf("tachibk")
        const val APP_ICON_CHANNEL = "app.yorin/app_icon"
        const val PHOTOS_CHANNEL = "app.yorin/photos"
        const val PIP_CHANNEL = "yorin/player_pip"
        const val BACKGROUND_CHANNEL = "yorin/player_background"
        const val WEB_AUTH_CHANNEL = "app.yorin/web_auth"
        const val SYNC_FOLDER_CHANNEL = "app.yorin/sync_folder"
    }
}
