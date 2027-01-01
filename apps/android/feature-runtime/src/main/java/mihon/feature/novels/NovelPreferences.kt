package mihon.feature.novels

import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.put
import tachiyomi.core.common.preference.Preference
import tachiyomi.core.common.preference.PreferenceStore
import tachiyomi.core.common.preference.getEnum

enum class NovelLibrarySort { TITLE, LAST_READ, DATE_ADDED, UNREAD }

/** The Library chips: the kinds and the two states, combined with "and". */
enum class NovelLibraryFilter { WEB, LIGHT, BOOK, DOWNLOADED, UNREAD }

@Inject
@SingleIn(AppScope::class)
class NovelPreferences(private val store: PreferenceStore) {

    /** The one-time startup pass of [NovelBookPlacement] ran on this device (not backed up). */
    val bookPlaceDone: Preference<Boolean> = store.getBoolean(Preference.appStateKey("novels_book_place_v1"), false)

    val librarySort: Preference<NovelLibrarySort> = store.getEnum("pref_novels_library_sort", NovelLibrarySort.TITLE)

    val librarySortDescending: Preference<Boolean> = store.getBoolean("pref_novels_library_sort_desc", false)

    /** Names of the active [NovelLibraryFilter]s. */
    val libraryFilters: Preference<Set<String>> = store.getStringSet("pref_novels_library_filters", emptySet())

    /** Ids of the plugin sources whose covers are "Catalog first". Private: kept off backups, this device only. */
    val catalogFirstSources: Preference<Set<String>> =
        store.getStringSet(Preference.privateKey("novels_cover_catalog_first"), emptySet())

    /** The old own set of hidden plugins; `NovelHiddenSourcesMigration` moves it into `SourcePreferences.disabledSources`. */
    val hiddenSources: Preference<Set<String>> = store.getStringSet("pref_novels_hidden_sources", emptySet())

    /** How every PDF is shown (`PdfView.parseView`). */
    val pdfView = store.getString("pref_novels_pdf_view", "")

    /** One PDF's fit and zoom (`PdfView.parseBook`); private, so backups do not carry a key per book. */
    fun pdfBook(novelId: Long): Preference<String> =
        store.getString(Preference.privateKey("novels_pdf_book_$novelId"), "")

    private val globalSettings = store.getString("pref_novels_reader_settings_v2", "")

    // The form before the customisation: enum names, `margin`, `justify` and the two separate switches.
    private val legacySettings = store.getString("pref_novels_reader_settings", "")
    private val legacyVolumeKeys = store.getBoolean("pref_novels_volume_keys", false)
    private val legacyKeepScreenOn = store.getBoolean("pref_novels_keep_screen_on", true)

    /** `novels.profiles`: the JSON of up to five named settings sets. */
    private val profileText = store.getString("pref_novels_reader_profiles", "")

    /** Continuous scroll in the text reader: scroll mode that carries on into the next chapter. */
    val readerContinuous = store.getBoolean("pref_novels_reader_continuous", false)

    /** The reading pace the reader measured (words a minute), sent back as its seed; 0 = none yet. */
    val readerPace = store.getInt("pref_novels_reader_wpm", 0)

    /** Words and milliseconds of reading so far, for the measured reading speed. */
    private val paceWords = store.getFloat("pref_novels_pace_words", 0f)
    private val paceMs = store.getLong("pref_novels_pace_ms", 0L)

    fun globalReaderSettings(): NovelReaderSettings {
        val text = globalSettings.get()
        if (text.isNotEmpty()) return NovelReaderSettings.parse(text)
        return migrate(legacySettings.get(), withSwitches = true) ?: NovelReaderSettings.INITIAL
    }

    /** A title's own settings, null while it follows the global ones. */
    fun titleReaderSettings(novelId: Long): NovelReaderSettings? {
        val text = titleSettings(novelId).get()
        if (text.isNotEmpty()) return NovelReaderSettings.parse(text)
        return migrate(legacyTitleSettings(novelId).get(), withSwitches = false)
    }

    fun readerSettings(novelId: Long): NovelReaderSettings = titleReaderSettings(novelId) ?: globalReaderSettings()

    /** Saves [settings] for the title when [perTitle], else globally and drops the title's own. */
    fun saveReaderSettings(settings: NovelReaderSettings, novelId: Long, perTitle: Boolean) {
        val text = settings.toJson().toString()
        if (perTitle) {
            titleSettings(novelId).set(text)
        } else {
            globalSettings.set(text)
            titleSettings(novelId).delete()
            legacyTitleSettings(novelId).delete()
        }
    }

    fun profiles(): List<NovelReaderProfile> = NovelReaderProfiles.parse(profileText.get())

    fun saveProfiles(profiles: List<NovelReaderProfile>) = profileText.set(NovelReaderProfiles.encode(profiles))

    /** The profiles as `novels.profiles` text, or null when there are none. */
    fun profilesText(): String? = profiles().takeIf { it.isNotEmpty() }?.let(NovelReaderProfiles::encode)

    fun restoreProfiles(text: String) = profileText.set(NovelReaderProfiles.encode(NovelReaderProfiles.parse(text)))

    val wordsPerMinute: Double
        get() = NovelReadingMath.wordsPerMinute(paceWords.get().toDouble(), paceMs.get())

    fun recordReading(words: Double, ms: Long) {
        if (words <= 0 || ms <= 0) return
        paceWords.set(paceWords.get() + words.toFloat())
        paceMs.set(paceMs.get() + ms)
    }

    private fun titleSettings(novelId: Long) = store.getString("pref_novels_reader_settings_v2_$novelId", "")

    private fun legacyTitleSettings(novelId: Long) = store.getString("pref_novels_reader_settings_$novelId", "")

    private fun migrate(text: String, withSwitches: Boolean): NovelReaderSettings? {
        if (text.isEmpty()) return null
        val old = runCatching { Json.parseToJsonElement(text) as? JsonObject }.getOrNull() ?: return null
        return NovelReaderSettings.INITIAL.apply(legacyToCurrent(old, withSwitches))
    }

    private fun legacyToCurrent(old: JsonObject, withSwitches: Boolean): JsonObject {
        fun id(key: String) = (old[key] as? JsonPrimitive)?.contentOrNull?.lowercase()
        val theme = id("theme")?.let { NovelReaderTheme.of(it) } ?: NovelReaderTheme.PAPER
        val follow = (old["followSystem"] as? JsonPrimitive)?.contentOrNull != "false"
        val dark = theme == NovelReaderTheme.NIGHT || theme == NovelReaderTheme.BLACK
        return buildJsonObject {
            put("theme", theme.id)
            put("followSystem", follow)
            // Following the system used to keep the chosen theme when it fitted, else Paper or Night.
            put("dayTheme", if (dark) "paper" else theme.id)
            put("nightTheme", if (dark) theme.id else "night")
            id("font")?.let { put("font", it.replace('_', '-')) }
            old["fontSize"]?.let { put("fontSize", it) }
            old["lineSpacing"]?.let { put("lineSpacing", it) }
            id("margin")?.let { put("margin", it) }
            old["justify"]?.let { put("justify", it) }
            id("layout")?.let { put("mode", it) }
            if (withSwitches) {
                put("volumeKeys", legacyVolumeKeys.get())
                put("keepAwake", legacyKeepScreenOn.get())
            }
        }
    }
}
