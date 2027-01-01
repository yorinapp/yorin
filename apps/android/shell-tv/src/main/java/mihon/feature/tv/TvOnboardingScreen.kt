package mihon.feature.tv

import android.content.ActivityNotFoundException
import android.content.Intent
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.scale
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.toggleableState
import androidx.compose.ui.state.ToggleableState
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.Icon
import androidx.tv.material3.Text
import cafe.adriel.voyager.core.screen.Screen
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.icerock.moko.resources.StringResource
import eu.kanade.presentation.more.settings.screen.data.RestoreBackupScreen
import eu.kanade.tachiyomi.util.system.toast
import mihon.app.di.appGraph
import mihon.feature.media.ui.MediaMode
import mihon.feature.media.ui.MediaModes
import mihon.feature.media.ui.label
import mihon.feature.sources.SourcesScreen
import mihon.feature.transfer.ReceiveFromPhoneScreen
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Book
import mihon.icons.materialsymbols.rounded.Check
import mihon.icons.materialsymbols.rounded.LocalLibrary
import mihon.icons.materialsymbols.rounded.Mobile
import mihon.icons.materialsymbols.rounded.Movie
import mihon.icons.materialsymbols.rounded.SmartDisplay
import mihon.icons.materialsymbols.rounded.Sync
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import yorin.shell.tv.TvUtilityHostScreen

enum class TvOnboardingStep { WELCOME, MODES, SOURCES }

private val setupModes = listOf(MediaMode.ANIME, MediaMode.MOVIES_TV, MediaMode.MANGA, MediaMode.NOVELS)
private val setupBody = Color(0xFFCBC9D4)
private val setupHint = Color(0xFF9794A2)
private val setupPill = Color(0xFF34323E)

@Composable
fun TvOnboardingScreen(onComplete: () -> Unit) {
    val context = LocalContext.current
    val navigator = LocalNavigator.currentOrThrow
    val graph = context.appGraph
    val media = graph.mediaPreferences
    val shown = graph.basePreferences.shownOnboardingFlow
    var step by rememberSaveable { mutableStateOf(TvOnboardingStep.WELCOME) }
    var selected by rememberSaveable {
        val initial = if (media.hiddenModes.isSet() || shown.get()) {
            MediaModes.on(media.flags())
        } else {
            setOf(MediaMode.ANIME, MediaMode.MOVIES_TV)
        }
        mutableStateOf(initial)
    }

    fun finish(destination: Screen? = null) {
        shown.set(true)
        onComplete()
        if (destination != null) navigator.push(TvUtilityHostScreen(destination))
    }

    val backup = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) {
            try {
                context.contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            } catch (_: SecurityException) {
                context.toast(MR.strings.file_picker_uri_permission_unsupported)
                return@rememberLauncherForActivityResult
            }
            finish(RestoreBackupScreen(uri.toString()))
        }
    }
    BackHandler(enabled = step != TvOnboardingStep.WELCOME) {
        step = if (step == TvOnboardingStep.SOURCES) TvOnboardingStep.MODES else TvOnboardingStep.WELCOME
    }
    TvTheme {
        TvOnboardingShowcase(
            step = step,
            selectedModes = selected,
            onStart = { step = TvOnboardingStep.MODES },
            onToggle = { mode ->
                if (mode !in selected) {
                    selected += mode
                } else if (selected.size > 1) {
                    selected -= mode
                }
            },
            onContinue = {
                media.apply(
                    MediaModes.Flags(
                        hidden = (setupModes - selected).map { it.name }.toSet(),
                        mediaEnabled = selected.any { it.isMedia },
                        novelsEnabled = MediaMode.NOVELS in selected,
                    ),
                )
                step = TvOnboardingStep.SOURCES
            },
            onPhone = { finish(ReceiveFromPhoneScreen) },
            onTypeLink = { finish(SourcesScreen()) },
            onRestore = {
                try {
                    backup.launch(arrayOf("*/*"))
                } catch (_: ActivityNotFoundException) {
                    context.toast(MR.strings.tv_no_file_picker)
                }
            },
            onSkip = { finish() },
        )
    }
}

@Composable
internal fun TvOnboardingShowcase(
    step: TvOnboardingStep,
    selectedModes: Set<MediaMode>,
    focusedIndex: Int = 0,
    onStart: () -> Unit = {},
    onToggle: (MediaMode) -> Unit = {},
    onContinue: () -> Unit = {},
    onPhone: () -> Unit = {},
    onTypeLink: () -> Unit = {},
    onRestore: () -> Unit = {},
    onSkip: () -> Unit = {},
) {
    BoxWithConstraints(Modifier.fillMaxSize().background(TvPalette.Ground), contentAlignment = Alignment.Center) {
        val scale = minOf(maxWidth / 1280.dp, maxHeight / 720.dp)
        val density = LocalDensity.current
        CompositionLocalProvider(LocalDensity provides Density(density.density * scale, density.fontScale)) {
            Box(
                Modifier.size(1280.dp, 720.dp).drawBehind {
                    val welcome = step == TvOnboardingStep.WELCOME
                    val glow = if (welcome) Offset(875.dp.toPx(), 180.dp.toPx()) else Offset(center.x, 0f)
                    drawRect(
                        Brush.radialGradient(
                            colors = listOf(if (welcome) Color(0xFF32275D) else Color(0xFF282147), TvPalette.Ground),
                            center = glow,
                            radius = if (welcome) 800.dp.toPx() else 535.dp.toPx(),
                        ),
                    )
                },
            ) {
                when (step) {
                    TvOnboardingStep.WELCOME -> Welcome(focusedIndex, onStart, onRestore, onPhone)
                    TvOnboardingStep.MODES -> ModeSetup(selectedModes, focusedIndex, onToggle, onContinue)
                    TvOnboardingStep.SOURCES -> SourceSetup(focusedIndex, onPhone, onTypeLink, onRestore, onSkip)
                }
            }
        }
    }
}

@Composable
private fun Modifier.setupFocus(initial: Boolean): Modifier {
    if (!initial) return this
    val requester = remember { FocusRequester() }
    LaunchedEffect(requester) { requester.requestFocus() }
    return focusRequester(requester)
}

@Composable
private fun Welcome(focusedIndex: Int, onStart: () -> Unit, onRestore: () -> Unit, onPhone: () -> Unit) {
    Canvas(Modifier.fillMaxSize()) {
        val orb = Offset(970.dp.toPx(), 250.dp.toPx())
        drawCircle(
            Brush.radialGradient(listOf(TvModeAccents.Anime.copy(alpha = 0.4f), Color.Transparent), orb, 245.dp.toPx()),
            radius = 245.dp.toPx(),
            center = orb,
        )
        drawCircle(Color(0xFF32265E), radius = 124.dp.toPx(), center = orb)
        drawCircle(TvModeAccents.Anime, radius = 121.dp.toPx(), center = orb, style = Stroke(18.dp.toPx()))
        drawCircle(
            Brush.radialGradient(
                colors = listOf(Color(0xFFFFF5DB), Color(0xFFF4DBA8), Color(0xFFE6C582)),
                center = orb - Offset(12.dp.toPx(), 12.dp.toPx()),
                radius = 80.dp.toPx(),
            ),
            radius = 60.dp.toPx(),
            center = orb,
        )
    }
    Column(Modifier.fillMaxSize().padding(start = 112.dp, top = 168.dp, bottom = 38.dp)) {
        Text(stringResource(MR.strings.tvui_welcome_eyebrow), style = TvType.RowHeader, color = Color(0xFFFFA8D2))
        Spacer(Modifier.height(17.dp))
        Text(
            stringResource(MR.strings.tvui_welcome_title).replaceFirst(", ", ",\n"),
            modifier = Modifier.width(510.dp),
            style = TvType.Display.copy(fontSize = 62.sp, lineHeight = 61.sp, fontWeight = FontWeight.Black),
            color = TvPalette.TextPrimary,
        )
        Spacer(Modifier.height(22.dp))
        Text(
            stringResource(MR.strings.tvui_welcome_subtitle),
            modifier = Modifier.width(590.dp),
            style = TvType.Body.copy(fontSize = 20.sp, lineHeight = 28.sp),
            color = setupBody,
        )
        Spacer(Modifier.height(22.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            SetupPill(MR.strings.tvui_welcome_get_started, focusedIndex == 0, onStart)
            SetupPill(MR.strings.tvui_welcome_restore_backup, focusedIndex == 1, onRestore)
            SetupPill(MR.strings.tvui_welcome_link_phone, focusedIndex == 2, onPhone, MaterialSymbols.Rounded.Mobile)
        }
        Spacer(Modifier.weight(1f))
        Text(stringResource(MR.strings.tvui_welcome_footer), style = TvType.Body, color = setupHint)
    }
}

@Composable
private fun SetupPill(label: StringResource, initial: Boolean, onClick: () -> Unit, icon: ImageVector? = null) {
    TvPillButton(
        label = stringResource(label),
        onClick = onClick,
        modifier = Modifier.setupFocus(initial),
        icon = icon,
        accent = setupPill,
        contentPadding = PaddingValues(horizontal = 26.dp, vertical = 16.dp),
    )
}

@Composable
private fun SetupHeader(number: Int, title: StringResource, subtitle: StringResource) {
    Text(
        stringResource(MR.strings.tvui_setup_step_of, number, 2),
        style = TvType.Label,
        color = TvPalette.TextSecondary,
    )
    Spacer(Modifier.height(6.dp))
    Text(
        stringResource(title),
        style = TvType.Display.copy(fontSize = 48.sp, lineHeight = 56.sp, fontWeight = FontWeight.Black),
        color = TvPalette.TextPrimary,
    )
    Spacer(Modifier.height(6.dp))
    Text(
        stringResource(subtitle),
        style = TvType.Body.copy(fontSize = 19.sp, lineHeight = 24.sp),
        color = TvPalette.TextSecondary,
    )
}

@Composable
private fun ModeSetup(
    selectedModes: Set<MediaMode>,
    focusedIndex: Int,
    onToggle: (MediaMode) -> Unit,
    onContinue: () -> Unit,
) {
    Column(
        modifier = Modifier.fillMaxSize().padding(horizontal = 126.dp, vertical = 70.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        SetupHeader(1, MR.strings.tvui_setup_modes_title, MR.strings.tvui_setup_modes_subtitle)
        Spacer(Modifier.height(60.dp))
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(28.dp)) {
            setupModes.forEachIndexed { index, mode ->
                val selected = mode in selectedModes
                val accent = TvModeAccents.forMode(mode)
                val (icon, description) = when (mode) {
                    MediaMode.ANIME -> MaterialSymbols.Rounded.SmartDisplay to MR.strings.tvui_setup_mode_anime_desc
                    MediaMode.MOVIES_TV -> MaterialSymbols.Rounded.Movie to MR.strings.tvui_setup_mode_movies_desc
                    MediaMode.MANGA -> MaterialSymbols.Rounded.LocalLibrary to MR.strings.tvui_setup_mode_manga_desc
                    MediaMode.NOVELS -> MaterialSymbols.Rounded.Book to MR.strings.tvui_setup_mode_books_desc
                }
                SetupCard(
                    modifier = Modifier.weight(1f).height(272.dp).setupFocus(focusedIndex == index),
                    accent = accent,
                    selected = selected,
                    onClick = { onToggle(mode) },
                ) {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                        SetupIcon(if (selected) accent else accent.copy(alpha = 0.38f), icon)
                        if (selected) {
                            Box(
                                Modifier.size(34.dp).background(accent, CircleShape),
                                contentAlignment = Alignment.Center,
                            ) {
                                Icon(MaterialSymbols.Rounded.Check, null, Modifier.size(18.dp), tint = Color.White)
                            }
                        } else {
                            Box(Modifier.size(34.dp).border(2.dp, TvPalette.TextMuted, CircleShape))
                        }
                    }
                    Spacer(Modifier.weight(1f))
                    Text(mode.label(), style = TvType.PanelTitle, color = TvPalette.TextPrimary)
                    Spacer(Modifier.height(6.dp))
                    CardDescription(description, maxLines = 2)
                }
            }
        }
        Spacer(Modifier.height(56.dp))
        TvPillButton(
            label = if (selectedModes.size == 1) {
                stringResource(MR.strings.tvui_setup_continue_one)
            } else {
                stringResource(MR.strings.tvui_setup_continue_count, selectedModes.size)
            },
            onClick = onContinue,
            modifier = Modifier.setupFocus(focusedIndex == setupModes.size),
            contentPadding = PaddingValues(horizontal = 40.dp, vertical = 19.dp),
            accent = setupPill,
            primary = true,
        )
    }
}

@Composable
private fun SourceSetup(
    focusedIndex: Int,
    onPhone: () -> Unit,
    onTypeLink: () -> Unit,
    onRestore: () -> Unit,
    onSkip: () -> Unit,
) {
    Column(Modifier.fillMaxSize().padding(horizontal = 112.dp, vertical = 44.dp)) {
        Spacer(Modifier.height(20.dp))
        SetupHeader(2, MR.strings.tvui_setup_sources_title, MR.strings.tvui_setup_sources_subtitle)
        Spacer(Modifier.weight(1f))
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(28.dp)) {
            SourceCard(
                modifier = Modifier.weight(1f).setupFocus(focusedIndex == 0),
                title = MR.strings.tvui_setup_phone_title,
                description = MR.strings.tvui_setup_phone_desc,
                icon = MaterialSymbols.Rounded.Mobile,
                accent = TvModeAccents.Anime,
                onClick = onPhone,
            ) {
                Spacer(Modifier.weight(1f))
                QrPreview()
            }
            SourceCard(
                modifier = Modifier.weight(1f).setupFocus(focusedIndex == 1),
                title = MR.strings.tvui_setup_type_link_title,
                description = MR.strings.tvui_setup_type_link_desc,
                icon = null,
                accent = TvModeAccents.Movies,
                onClick = onTypeLink,
            )
            SourceCard(
                modifier = Modifier.weight(1f).setupFocus(focusedIndex == 2),
                title = MR.strings.tvui_welcome_restore_backup,
                description = MR.strings.tvui_setup_restore_desc,
                icon = MaterialSymbols.Rounded.Sync,
                accent = TvModeAccents.Manga,
                onClick = onRestore,
            )
        }
        Spacer(Modifier.height(28.dp))
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            SetupPill(MR.strings.tvui_setup_skip, focusedIndex == 3, onSkip)
            Text(stringResource(MR.strings.tvui_setup_skip_hint), style = TvType.Body, color = setupHint)
        }
    }
}

@Composable
private fun SourceCard(
    modifier: Modifier,
    title: StringResource,
    description: StringResource,
    icon: ImageVector?,
    accent: Color,
    onClick: () -> Unit,
    extra: @Composable ColumnScope.() -> Unit = {},
) {
    SetupCard(modifier.height(336.dp), accent, onClick) {
        SetupIcon(accent, icon)
        Spacer(Modifier.height(12.dp))
        Text(
            stringResource(title),
            style = TvType.PanelTitle.copy(fontSize = 24.sp, lineHeight = 28.sp),
            color = TvPalette.TextPrimary,
        )
        Spacer(Modifier.height(12.dp))
        CardDescription(description, maxLines = 4)
        extra()
    }
}

@Composable
private fun CardDescription(description: StringResource, maxLines: Int) {
    Text(
        stringResource(description),
        style = TvType.Body,
        color = setupBody,
        maxLines = maxLines,
        overflow = TextOverflow.Ellipsis,
    )
}

@Composable
private fun SetupCard(
    modifier: Modifier,
    accent: Color,
    onClick: () -> Unit,
    selected: Boolean? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    val interaction = remember { MutableInteractionSource() }
    val focused by interaction.collectIsFocusedAsState()
    val wash = when (selected) {
        true -> 0.32f
        false -> 0f
        null -> if (focused) 0.22f else 0f
    }
    val scale = when {
        !focused || LocalTvReduceMotion.current -> 1f
        selected == null -> 1.03f
        else -> 1.06f
    }
    Column(
        modifier = modifier
            .scale(scale)
            .tvFocusGapRing(focused, cornerRadius = 16.dp, gap = 4.dp, ringWidth = 4.dp)
            .background(TvPalette.Panel, RoundedCornerShape(16.dp))
            .background(
                Brush.verticalGradient(0f to accent.copy(alpha = wash), 0.74f to Color.Transparent),
                RoundedCornerShape(16.dp),
            )
            .semantics { if (selected != null) toggleableState = ToggleableState(selected) }
            .clickable(
                interactionSource = interaction,
                indication = null,
                role = if (selected == null) Role.Button else Role.Checkbox,
                onClick = onClick,
            )
            .padding(if (selected == null) 28.dp else 24.dp),
        content = content,
    )
}

@Composable
private fun SetupIcon(accent: Color, icon: ImageVector?) {
    Box(
        Modifier.size(48.dp).background(accent, RoundedCornerShape(14.dp)),
        contentAlignment = Alignment.Center,
    ) {
        if (icon != null) {
            Icon(icon, null, Modifier.size(26.dp), tint = Color.White)
        } else {
            Canvas(Modifier.size(24.dp, 16.dp)) {
                drawRoundRect(Color.White, cornerRadius = CornerRadius(2.dp.toPx()), style = Stroke(2.dp.toPx()))
                for (row in 0..1) {
                    for (key in 0..4) {
                        drawCircle(Color.White, 1.dp.toPx(), Offset((4 + 4 * key).dp.toPx(), (4 + row * 4).dp.toPx()))
                    }
                }
                drawRect(Color.White, Offset(7.dp.toPx(), 11.dp.toPx()), Size(10.dp.toPx(), 2.dp.toPx()))
            }
        }
    }
}

@Composable
private fun QrPreview() {
    // Only ReceiveFromPhoneScreen can issue a scannable, one-time transfer invite.
    Canvas(Modifier.size(84.dp).background(Color.White, RoundedCornerShape(10.dp)).padding(9.dp)) {
        val cell = size.width / 11
        for (origin in listOf(Offset.Zero, Offset(cell * 6, 0f), Offset(0f, cell * 6))) {
            drawRect(TvPalette.Ground, origin, Size(cell * 5, cell * 5))
            drawRect(Color.White, origin + Offset(cell, cell), Size(cell * 3, cell * 3))
            drawRect(TvPalette.Ground, origin + Offset(cell * 2, cell * 2), Size(cell, cell))
        }
        for (row in 6..10) {
            for (column in 6..10) {
                if ((row + column) % 2 == 0) {
                    drawRect(TvPalette.Ground, Offset(cell * column, cell * row), Size(cell, cell))
                }
            }
        }
    }
}
