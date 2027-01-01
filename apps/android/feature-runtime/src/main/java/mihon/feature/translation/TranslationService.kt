package mihon.feature.translation

import android.content.Context
import okhttp3.OkHttpClient
import yorin.core.translation.TranslationConfig
import yorin.core.translation.TranslationDiskCache
import yorin.core.translation.TranslationEngine
import java.io.File

/** The app's one translator: the engine with its cache, keys, settings and the ML Kit device engine. */
class TranslationService(
    context: Context,
    client: OkHttpClient,
    val prefs: TranslationPreferences,
    val keys: TranslationKeys,
    val models: DeviceModelManager,
) {
    val device = MlKitTranslator()
    val cache = TranslationDiskCache(File(context.cacheDir, "translation"))
    val engine = TranslationEngine(client, cache, device, local = models)

    /** The defaults, with the mode, languages or provider a sheet changed. */
    fun config(
        mode: String = prefs.mode.get(),
        source: String = prefs.source.get(),
        target: String = prefs.effectiveTarget(),
    ): TranslationConfig =
        prefs.config(keys, mode, source, target, if (mode == "device") models.activeId() else "")

    /** Whether On device can translate into [code]: a downloaded AI model covers any language, ML Kit has its list. */
    fun deviceSupports(code: String): Boolean = models.activeId().isNotEmpty() || device.supports(code)

    /** True when the mode can run: a key is saved where one is needed. */
    fun ready(mode: String): Boolean = when (mode) {
        "key" -> {
            val p = yorin.core.translation.TranslationProviders.provider(prefs.provider.get())
            p != null && (p.key != "required" || keys.get(p.id) != null)
        }
        else -> true
    }
}
