package eu.kanade.presentation.more.settings.screen

import androidx.compose.runtime.Composable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.ui.platform.LocalContext
import eu.kanade.presentation.more.settings.Preference
import mihon.app.di.appGraph
import mihon.feature.translation.TranslationService
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource

/** Settings › Translation › Subtitles. */
object SettingsTranslationSubtitlesScreen : SearchableSettings {
    @Composable
    @ReadOnlyComposable
    override fun getTitleRes() = MR.strings.translation_subtitles

    @Composable
    override fun getPreferences(): List<Preference> =
        listOf(group(LocalContext.current.appGraph.translationService))

    @Composable
    fun group(service: TranslationService): Preference.PreferenceGroup {
        val prefs = service.prefs
        return Preference.PreferenceGroup(
            title = stringResource(MR.strings.translation_subtitles),
            preferenceItems = listOf(
                Preference.PreferenceItem.SwitchPreference(
                    preference = prefs.subtitlesSelectWhenReady,
                    title = stringResource(MR.strings.translation_subtitles_select),
                ),
                Preference.PreferenceItem.SwitchPreference(
                    preference = prefs.subtitlesSaveWithDownloads,
                    title = stringResource(MR.strings.translation_subtitles_save),
                ),
            ),
        )
    }
}

/** Settings › Translation › Books. */
object SettingsTranslationBooksScreen : SearchableSettings {
    @Composable
    @ReadOnlyComposable
    override fun getTitleRes() = MR.strings.translation_books

    @Composable
    override fun getPreferences(): List<Preference> =
        listOf(group(LocalContext.current.appGraph.translationService))

    @Composable
    fun group(service: TranslationService): Preference.PreferenceGroup {
        val prefs = service.prefs
        return Preference.PreferenceGroup(
            title = stringResource(MR.strings.translation_books),
            preferenceItems = listOf(
                Preference.PreferenceItem.ListPreference(
                    preference = prefs.booksShow,
                    entries = mapOf(
                        "translated" to stringResource(MR.strings.translation_book_translated),
                        "original" to stringResource(MR.strings.translation_book_original),
                        "both" to stringResource(MR.strings.translation_book_both),
                    ),
                    title = stringResource(MR.strings.translation_books_show),
                ),
                Preference.PreferenceItem.SliderPreference(
                    preference = prefs.booksAhead,
                    title = stringResource(MR.strings.translation_books_ahead),
                    valueRange = 1..10,
                ),
            ),
        )
    }
}
