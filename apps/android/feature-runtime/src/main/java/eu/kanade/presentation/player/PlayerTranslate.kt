package eu.kanade.presentation.player

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import eu.kanade.tachiyomi.ui.player.PlayerState
import eu.kanade.tachiyomi.ui.player.SubtitleOrigin
import eu.kanade.tachiyomi.ui.player.SubtitleTranslationState
import mihon.app.di.appGraph
import mihon.feature.translation.TranslationLanguageNames
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.focusRing
import yorin.core.translation.TranslationFailure
import yorin.core.translation.TranslationLanguages
import yorin.core.translation.TranslationProviders
import yorin.designsystem.theme.LocalDeviceCapabilities

private enum class TranslatePage { MAIN, TRACK, FROM, TO }

/** The Translate sheet: track, From and To, Translate with, then Translate. D-pad friendly: every row is a [CheckRow]. */
@Composable
internal fun TranslateSheet(state: PlayerState, actions: PlayerSheetActions) {
    val service = LocalContext.current.appGraph.translationService
    val prefs = service.prefs
    val tracks = remember(state.subtitles) {
        state.subtitles.withIndex().filter { it.value.origin != SubtitleOrigin.EMBEDDED }
    }
    var page by remember { mutableStateOf(TranslatePage.MAIN) }
    var track by remember(tracks, state.selectedSubtitle) {
        mutableIntStateOf(
            tracks.firstOrNull { it.index == state.selectedSubtitle }?.index ?: tracks.firstOrNull()?.index ?: -1,
        )
    }
    var from by remember { mutableStateOf(prefs.source.get()) }
    var to by remember { mutableStateOf(prefs.effectiveTarget()) }
    var mode by remember { mutableStateOf(prefs.mode.get()) }
    val tv = !LocalDeviceCapabilities.current.supportsTouchGestures
    val translation = state.subtitleTranslation

    BackHandler(enabled = page != TranslatePage.MAIN) { page = TranslatePage.MAIN }
    // A page change removes the row that held the remote's focus; without this it falls to the controls behind.
    val focus = remember { FocusRequester() }
    if (tv) {
        LaunchedEffect(page) {
            withFrameNanos {}
            runCatching { focus.requestFocus() }
        }
    }

    Column(
        Modifier.fillMaxWidth().focusRequester(focus).focusGroup(),
        verticalArrangement = Arrangement.spacedBy(if (tv) 5.dp else 8.dp),
    ) {
        when (page) {
            TranslatePage.TRACK -> tracks.forEach { (index, option) ->
                CheckRow(option.label, selected = index == track) {
                    track = index
                    page = TranslatePage.MAIN
                }
            }
            TranslatePage.FROM -> {
                CheckRow(stringResource(MR.strings.translation_detect), from == TranslationLanguages.AUTO) {
                    from = TranslationLanguages.AUTO
                    page = TranslatePage.MAIN
                }
                TranslationLanguages.all.forEach { l ->
                    CheckRow(TranslationLanguageNames.name(l.code), from == l.code) {
                        from = l.code
                        page = TranslatePage.MAIN
                    }
                }
            }
            TranslatePage.TO -> TranslationLanguages.all.forEach { l ->
                CheckRow(TranslationLanguageNames.name(l.code), to == l.code) {
                    to = l.code
                    page = TranslatePage.MAIN
                }
            }
            TranslatePage.MAIN -> {
                if (tracks.isEmpty()) {
                    Text(
                        stringResource(MR.strings.translation_choose_track),
                        fontSize = 13.sp,
                        color = Color.White.copy(alpha = 0.6f),
                    )
                } else {
                    CheckRow(
                        title = stringResource(MR.strings.translation_subtitle_track),
                        selected = false,
                        subtitle = state.subtitles.getOrNull(track)?.label,
                    ) { page = TranslatePage.TRACK }
                }
                CheckRow(
                    title = stringResource(MR.strings.translation_source),
                    selected = false,
                    subtitle = if (from == TranslationLanguages.AUTO) {
                        stringResource(MR.strings.translation_detect)
                    } else {
                        TranslationLanguageNames.name(from)
                    },
                ) { page = TranslatePage.FROM }
                CheckRow(
                    title = stringResource(MR.strings.translation_target),
                    selected = false,
                    subtitle = TranslationLanguageNames.name(to),
                ) { page = TranslatePage.TO }

                Text(
                    stringResource(MR.strings.translation_with).uppercase(),
                    fontSize = 12.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = Color.White.copy(alpha = 0.55f),
                    modifier = Modifier.padding(top = 6.dp),
                )
                val provider = TranslationProviders.provider(prefs.provider.get())
                val deviceOk = service.deviceSupports(to)
                listOf(
                    Triple("online", MR.strings.translation_online, stringResource(MR.strings.translation_online_note)),
                    Triple(
                        "device",
                        MR.strings.translation_device,
                        if (deviceOk) {
                            stringResource(MR.strings.translation_device_note)
                        } else {
                            stringResource(MR.strings.translation_failed_unsupported)
                        },
                    ),
                    Triple(
                        "key",
                        MR.strings.translation_key,
                        if (service.ready("key")) {
                            stringResource(MR.strings.translation_key_note, provider?.name.orEmpty())
                        } else {
                            stringResource(MR.strings.translation_key_missing)
                        },
                    ),
                ).forEach { (id, title, note) ->
                    CheckRow(
                        title = stringResource(title),
                        selected = mode == id,
                        subtitle = note,
                        enabled = (id != "key" || service.ready("key")) && (id != "device" || deviceOk),
                    ) { mode = id }
                }

                val running = translation.running
                TranslateButton(
                    text = stringResource(
                        if (running) MR.strings.action_cancel else MR.strings.translation_translate,
                    ),
                    enabled = running || track >= 0,
                ) {
                    if (running) {
                        actions.cancelTranslation()
                    } else {
                        prefs.source.set(from)
                        prefs.target.set(to)
                        prefs.mode.set(mode)
                        actions.translateSubtitle?.invoke(track, service.config(mode, from, to))
                        actions.close()
                    }
                }
                Text(
                    stringResource(MR.strings.translation_start_here),
                    fontSize = 13.sp,
                    color = Color.White.copy(alpha = 0.6f),
                    textAlign = TextAlign.Center,
                    modifier = Modifier.fillMaxWidth(),
                )
                if (translation.unsupported) {
                    Text(
                        stringResource(MR.strings.translation_no_text_track),
                        fontSize = 13.sp,
                        color = Color.White.copy(alpha = 0.6f),
                    )
                }
                if (tv) {
                    Text(
                        stringResource(MR.strings.translation_tv_note),
                        fontSize = 12.sp,
                        color = Color.White.copy(alpha = 0.5f),
                    )
                }
            }
        }
    }
}

@Composable
private fun TranslateButton(text: String, enabled: Boolean, onClick: () -> Unit) {
    val tv = !LocalDeviceCapabilities.current.supportsTouchGestures
    val shape = RoundedCornerShape(if (tv) 9.dp else 12.dp)
    Text(
        text = text,
        color = Color.White,
        fontSize = if (tv) 14.sp else 17.sp,
        fontWeight = FontWeight.SemiBold,
        textAlign = TextAlign.Center,
        modifier = Modifier
            .fillMaxWidth()
            .focusRing()
            .clip(shape)
            .background(Color(0xFFFF375F).copy(alpha = if (enabled) 1f else 0.4f))
            .clickable(enabled = enabled, onClick = onClick)
            .padding(vertical = if (tv) 8.dp else 13.dp),
    )
}

/** "Translating… up to 12:40", or after a failure "Translated up to 12:40 · Retry" with the other modes. */
@Composable
fun TranslationBanner(
    translation: SubtitleTranslationState,
    currentMode: String,
    readyModes: List<String>,
    onRetry: () -> Unit,
    onTryMode: (String) -> Unit,
    onStop: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val failed = translation.failure != null
    if (!translation.running && !failed) return
    val time = formatTime(translation.upToMs)
    // The remote has no other way into the banner, so a failure takes focus to Retry.
    val retryFocus = remember { FocusRequester() }
    if (failed && !LocalDeviceCapabilities.current.supportsTouchGestures) {
        LaunchedEffect(Unit) {
            withFrameNanos {}
            runCatching { retryFocus.requestFocus() }
        }
    }
    Column(
        modifier = modifier.readerGlass(
            RoundedCornerShape(20.dp),
            tint = 0.55f,
        ).padding(horizontal = 14.dp, vertical = 8.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(
            text = if (failed) {
                stringResource(MR.strings.translation_up_to_time, time)
            } else {
                stringResource(MR.strings.translation_working) + " " + time
            },
            fontSize = 13.sp,
            fontWeight = FontWeight.SemiBold,
            color = Color.White,
        )
        if (failed) {
            Text(
                text = failureText(translation.failure, translation.failureMessage),
                fontSize = 12.sp,
                color = Color.White.copy(alpha = 0.7f),
                textAlign = TextAlign.Center,
            )
            Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                BannerAction(stringResource(MR.strings.translation_retry), Modifier.focusRequester(retryFocus), onRetry)
                readyModes.filter { it != currentMode }.forEach { mode ->
                    BannerAction(
                        stringResource(
                            MR.strings.translation_try_other,
                            stringResource(
                                when (mode) {
                                    "online" -> MR.strings.translation_online
                                    "device" -> MR.strings.translation_device
                                    else -> MR.strings.translation_key
                                },
                            ),
                        ),
                    ) { onTryMode(mode) }
                }
            }
        } else {
            BannerAction(stringResource(MR.strings.action_cancel), onClick = onStop)
        }
    }
}

@Composable
private fun BannerAction(text: String, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val shape = RoundedCornerShape(50)
    Text(
        text = text,
        fontSize = 13.sp,
        fontWeight = FontWeight.Bold,
        color = Color.White,
        modifier = modifier
            .focusRing()
            .clip(shape)
            .clickable(onClick = onClick)
            .padding(horizontal = 10.dp, vertical = 6.dp),
    )
}

@Composable
private fun failureText(kind: TranslationFailure.Kind?, message: String?): String = when (kind) {
    TranslationFailure.Kind.RATE_LIMITED -> stringResource(MR.strings.translation_failed_rate)
    TranslationFailure.Kind.AUTH -> stringResource(MR.strings.translation_failed_auth)
    TranslationFailure.Kind.BAD_REPLY -> stringResource(MR.strings.translation_failed_reply)
    TranslationFailure.Kind.UNSUPPORTED -> stringResource(MR.strings.translation_failed_unsupported)
    TranslationFailure.Kind.DEVICE -> stringResource(MR.strings.translation_failed_device, message.orEmpty())
    else -> stringResource(MR.strings.translation_failed_network, message.orEmpty())
}

private fun formatTime(ms: Long): String {
    val total = ms / 1000
    val h = total / 3600
    val m = total / 60 % 60
    val s = total % 60
    return if (h > 0) "%d:%02d:%02d".format(h, m, s) else "%02d:%02d".format(m, s)
}
