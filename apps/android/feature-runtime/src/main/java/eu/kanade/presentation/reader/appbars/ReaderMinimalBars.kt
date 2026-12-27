package eu.kanade.presentation.reader.appbars

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.BiasAlignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalViewConfiguration
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import eu.kanade.presentation.components.GlassTheme
import eu.kanade.presentation.reader.pageLabel
import eu.kanade.tachiyomi.ui.reader.setting.MinimalAction
import eu.kanade.tachiyomi.ui.reader.setting.MinimalButtonsSide
import eu.kanade.tachiyomi.ui.reader.setting.MinimalSliderPlacement
import eu.kanade.tachiyomi.ui.reader.setting.MinimalSliderSide
import eu.kanade.tachiyomi.ui.reader.setting.ReaderOrientation
import eu.kanade.tachiyomi.ui.reader.setting.ReaderShortcut
import eu.kanade.tachiyomi.ui.reader.setting.ReaderShortcuts
import eu.kanade.tachiyomi.ui.reader.setting.ShortcutAssignments
import eu.kanade.tachiyomi.ui.reader.setting.ShortcutGesture
import mihon.icons.custommaterialsymbols.CustomMaterialSymbols
import mihon.icons.custommaterialsymbols.rounded.CropOff
import mihon.icons.custommaterialsymbols.rounded.ReaderLongStrip
import mihon.icons.custommaterialsymbols.rounded.ReaderRightToLeft
import mihon.icons.custommaterialsymbols.rounded.ScreenshotFrame
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Bedtime
import mihon.icons.materialsymbols.rounded.Bookmark
import mihon.icons.materialsymbols.rounded.BookmarkAdd
import mihon.icons.materialsymbols.rounded.Close
import mihon.icons.materialsymbols.rounded.Crop
import mihon.icons.materialsymbols.rounded.Download
import mihon.icons.materialsymbols.rounded.FormatListNumbered
import mihon.icons.materialsymbols.rounded.Info
import mihon.icons.materialsymbols.rounded.MobileRotate
import mihon.icons.materialsymbols.rounded.Settings
import mihon.icons.materialsymbols.rounded.Share
import mihon.icons.materialsymbols.rounded.SkipNext
import mihon.icons.materialsymbols.rounded.SkipPrevious
import mihon.icons.materialsymbols.roundedfilled.Bookmark
import mihon.icons.materialsymbols.roundedfilled.Pause
import mihon.icons.materialsymbols.roundedfilled.PlayArrow
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.tvFocusOnEnter
import tachiyomi.presentation.core.util.tvInitialFocus
import yorin.designsystem.components.YorinDropdownMenu
import yorin.designsystem.components.YorinDropdownMenuItem
import yorin.designsystem.theme.LocalDeviceCapabilities

private val minimalFade = tween<Float>(150)
private val minimalFill = Color(0x8C282830)
private val minimalOutline = Color.White.copy(alpha = 0.14f)
private val minimalSize = 48.dp

/** The translucent rounded look of every control in the Minimal style. */
private fun Modifier.minimalGlass(shape: Shape = CircleShape): Modifier = this
    .clip(shape)
    .background(minimalFill)
    .border(0.5.dp, minimalOutline, shape)

/** A button under Settings in the Minimal style, already resolved to what it shows and does right now. */
data class MinimalExtraButton(
    val icon: ImageVector,
    val description: String,
    val highlighted: Boolean,
    val enabled: Boolean,
    val onClick: () -> Unit,
    val tip: (@Composable () -> Unit)? = null,
)

/**
 * The Minimal reader style: only small translucent controls at the edges, nothing spans the page. They fade in and
 * out together, with the same spec the regular bars use.
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun ReaderMinimalBars(
    visible: Boolean,
    mangaTitle: String?,
    chapterTitle: String?,
    navigateUp: () -> Unit,
    onChapterInfo: (() -> Unit)?,
    onClickSettings: () -> Unit,
    extraButtons: List<MinimalExtraButton>,
    sliderSide: MinimalSliderSide,
    sliderPlacement: MinimalSliderPlacement,
    buttonsSide: MinimalButtonsSide,
    rightToLeft: Boolean,
    showSlider: Boolean,
    showChapterButtons: Boolean,
    currentPage: Int,
    totalPages: Int,
    onPageIndexChange: (Int) -> Unit,
    onPageIndexChangeFinished: () -> Unit,
    onNextChapter: () -> Unit,
    enabledNext: Boolean,
    onPreviousChapter: () -> Unit,
    enabledPrevious: Boolean,
    assignments: ShortcutAssignments,
    menuItems: List<ReaderShortcut>,
    onShortcut: (ReaderShortcut) -> Unit,
    onEditShortcuts: () -> Unit,
    onPageActions: () -> Unit,
) {
    GlassTheme {
        AnimatedVisibility(visible = visible, enter = fadeIn(minimalFade), exit = fadeOut(minimalFade)) {
            Box(modifier = Modifier.fillMaxSize()) {
                Row(
                    modifier = Modifier
                        .statusBarsPadding()
                        .padding(horizontal = 16.dp, vertical = 6.dp)
                        .fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    MinimalButton(
                        icon = MaterialSymbols.Rounded.Close,
                        description = stringResource(MR.strings.action_close),
                        onClick = navigateUp,
                    )
                    TitlePill(mangaTitle, chapterTitle, onChapterInfo, Modifier.weight(1f))
                }

                val settingsColumn = @Composable { modifier: Modifier ->
                    Column(
                        modifier = modifier
                            .statusBarsPadding()
                            .padding(top = 6.dp + minimalSize + 8.dp, start = 16.dp, end = 16.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        MinimalButton(
                            icon = MaterialSymbols.Rounded.Settings,
                            description = stringResource(MR.strings.action_settings),
                            onClick = onClickSettings,
                            // On TV the controls open on the page slider, or here without it
                            modifier = tvInitialFocus(enabled = !showSlider || totalPages <= 0),
                        )
                        extraButtons.forEach { extra ->
                            Box {
                                MinimalButton(
                                    icon = extra.icon,
                                    description = extra.description,
                                    onClick = extra.onClick,
                                    highlighted = extra.highlighted,
                                    enabled = extra.enabled,
                                )
                                extra.tip?.invoke()
                            }
                        }
                    }
                }
                val onRight = sliderSide == MinimalSliderSide.RIGHT
                settingsColumn(
                    Modifier.align(
                        if (buttonsSide ==
                            MinimalButtonsSide.RIGHT
                        ) {
                            Alignment.TopEnd
                        } else {
                            Alignment.TopStart
                        },
                    ),
                )
                // On the same edge the slider column starts below the Settings buttons.
                // A bottom slider counts as left: its shortcuts and chapter column stays on the left.
                val sharedEdge = (buttonsSide == MinimalButtonsSide.RIGHT) == onRight
                val settingsHeight = if (sharedEdge) {
                    (minimalSize + 8.dp) * (1 + extraButtons.size)
                } else {
                    0.dp
                }

                val sideSlider = showSlider && totalPages > 0 && sliderSide != MinimalSliderSide.BOTTOM
                // The left column keeps clear of the title row and the system bars; the slider takes what is left.
                BoxWithConstraints(
                    modifier = Modifier
                        .fillMaxSize()
                        .statusBarsPadding()
                        .navigationBarsPadding()
                        .padding(
                            top = 6.dp + minimalSize + 8.dp + settingsHeight,
                            bottom = 8.dp,
                            start = 16.dp,
                            end = 16.dp,
                        ),
                ) {
                    val fixed = minimalSize + 8.dp + (if (showChapterButtons) minimalSize * 2 + 8.dp else 0.dp)
                    val sliderHeight = (maxHeight - fixed - 8.dp).coerceIn(60.dp, 180.dp)
                    val vertical = if (sliderSide == MinimalSliderSide.BOTTOM) 1f else sliderPlacement.bias
                    Column(
                        modifier = Modifier.align(BiasAlignment(if (onRight) 1f else -1f, vertical)),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                    ) {
                        ShortcutsButton(assignments, menuItems, onShortcut, onEditShortcuts, onPageActions)
                        if (sideSlider) {
                            PageSlider(
                                currentPage,
                                totalPages,
                                sliderHeight,
                                onPageIndexChange,
                                onPageIndexChangeFinished,
                            )
                        }
                        if (showChapterButtons) {
                            Column(modifier = Modifier.minimalGlass(CircleShape)) {
                                IconButton(
                                    onClick = onPreviousChapter,
                                    enabled = enabledPrevious,
                                    modifier = Modifier.size(minimalSize),
                                ) {
                                    Icon(
                                        MaterialSymbols.Rounded.SkipPrevious,
                                        stringResource(MR.strings.action_previous_chapter),
                                        modifier = Modifier.size(20.dp).rotate(-90f),
                                    )
                                }
                                IconButton(
                                    onClick = onNextChapter,
                                    enabled = enabledNext,
                                    modifier = Modifier.size(minimalSize),
                                ) {
                                    Icon(
                                        MaterialSymbols.Rounded.SkipNext,
                                        stringResource(MR.strings.action_next_chapter),
                                        modifier = Modifier.size(20.dp).rotate(90f),
                                    )
                                }
                            }
                        }
                    }
                }

                if (showSlider && totalPages > 0 && sliderSide == MinimalSliderSide.BOTTOM) {
                    HorizontalPageSlider(
                        currentPage = currentPage,
                        totalPages = totalPages,
                        rightToLeft = rightToLeft,
                        onPageIndexChange = onPageIndexChange,
                        onPageIndexChangeFinished = onPageIndexChangeFinished,
                        modifier = Modifier
                            .align(Alignment.BottomCenter)
                            .navigationBarsPadding()
                            .padding(start = 16.dp + minimalSize + 8.dp, end = 16.dp, bottom = 8.dp),
                    )
                }
            }
        }
    }
}

@Composable
private fun MinimalButton(
    icon: ImageVector,
    description: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    highlighted: Boolean = false,
    enabled: Boolean = true,
) {
    IconButton(
        onClick = onClick,
        enabled = enabled,
        modifier = modifier.size(minimalSize).minimalGlass().alpha(if (enabled) 1f else 0.35f),
    ) {
        Icon(
            icon,
            description,
            modifier = Modifier.size(20.dp),
            tint = if (highlighted) MaterialTheme.colorScheme.primary else LocalContentColor.current,
        )
    }
}

@Composable
private fun TitlePill(
    mangaTitle: String?,
    chapterTitle: String?,
    onChapterInfo: (() -> Unit)?,
    modifier: Modifier = Modifier,
) {
    Row(
        modifier = modifier
            .height(minimalSize)
            .minimalGlass(CircleShape)
            .padding(start = 16.dp, end = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = mangaTitle.orEmpty(),
                fontSize = 14.sp,
                fontWeight = FontWeight.SemiBold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            if (!chapterTitle.isNullOrBlank()) {
                Text(
                    text = chapterTitle,
                    fontSize = 12.sp,
                    color = Color.White.copy(alpha = 0.7f),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
        if (onChapterInfo != null && !chapterTitle.isNullOrBlank()) {
            IconButton(onClick = onChapterInfo, modifier = Modifier.size(36.dp)) {
                Icon(
                    MaterialSymbols.Rounded.Info,
                    stringResource(MR.strings.reader_chapter_info),
                    modifier = Modifier.size(20.dp),
                )
            }
        }
    }
}

/**
 * The dashed rounded square: tap opens the shortcuts menu, long press, double tap and a swipe either way run the
 * actions assigned to them.
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun ShortcutsButton(
    assignments: ShortcutAssignments,
    menuItems: List<ReaderShortcut>,
    onShortcut: (ReaderShortcut) -> Unit,
    onEditShortcuts: () -> Unit,
    onPageActions: () -> Unit,
) {
    var expanded by remember { mutableStateOf(false) }
    val threshold = LocalViewConfiguration.current.touchSlop * 4
    val shortcutsDescription = stringResource(MR.strings.reader_shortcuts_button)

    Box {
        Box(
            modifier = Modifier
                .size(minimalSize)
                .minimalGlass()
                .pointerInput(assignments, threshold) {
                    var dx = 0f
                    var dy = 0f
                    detectDragGestures(
                        onDragStart = {
                            dx = 0f
                            dy = 0f
                        },
                        onDragEnd = {
                            ReaderShortcuts.swipe(dx, dy, threshold)?.let { onShortcut(assignments.actionFor(it)) }
                        },
                    ) { change, amount ->
                        change.consume()
                        dx += amount.x
                        dy += amount.y
                    }
                }
                .combinedClickable(
                    onClick = { expanded = true },
                    onLongClick = { onShortcut(assignments.actionFor(ShortcutGesture.LONG_PRESS)) },
                    onDoubleClick = { onShortcut(assignments.actionFor(ShortcutGesture.DOUBLE_TAP)) },
                )
                .semantics { contentDescription = shortcutsDescription }
                .drawBehind {
                    val side = 20.dp.toPx()
                    val topLeft = Offset((size.width - side) / 2, (size.height - side) / 2)
                    drawRoundRect(
                        color = Color.White,
                        topLeft = topLeft,
                        size = Size(side, side),
                        cornerRadius = CornerRadius(3.5.dp.toPx()),
                        style = Stroke(
                            width = 2.dp.toPx(),
                            pathEffect = PathEffect.dashPathEffect(floatArrayOf(3.2.dp.toPx(), 2.6.dp.toPx())),
                        ),
                    )
                },
        )
        YorinDropdownMenu(
            expanded = expanded,
            onDismissRequest = { expanded = false },
            modifier = Modifier.tvFocusOnEnter(expanded),
        ) {
            menuItems.forEach { shortcut ->
                YorinDropdownMenuItem(
                    label = shortcut.label(),
                    trailingIcon = {
                        val gestures = assignments.gesturesFor(shortcut).map { it.label() }
                        if (gestures.isNotEmpty()) {
                            Text(
                                text = gestures.joinToString(" · "),
                                fontSize = 12.sp,
                                color = Color.White.copy(alpha = 0.6f),
                            )
                        }
                    },
                    onClick = {
                        expanded = false
                        onShortcut(shortcut)
                    },
                )
            }
            YorinDropdownMenuItem(
                label = stringResource(MR.strings.reader_shortcut_edit),
                onClick = {
                    expanded = false
                    onEditShortcuts()
                },
            )
            // The page's actions, which only a long tap opens otherwise
            if (LocalDeviceCapabilities.current.isDpad) {
                YorinDropdownMenuItem(
                    label = stringResource(MR.strings.reader_page_actions),
                    onClick = {
                        expanded = false
                        onPageActions()
                    },
                )
            }
        }
    }
}

/** The vertical page capsule: fills with progress, shows the page and the total, drag or tap to scrub. */
@Composable
private fun PageSlider(
    currentPage: Int,
    totalPages: Int,
    height: Dp,
    onPageIndexChange: (Int) -> Unit,
    onPageIndexChangeFinished: () -> Unit,
) {
    var size by remember { mutableStateOf(IntSize.Zero) }
    val fill = ReaderShortcuts.fillFraction(currentPage, totalPages)
    val description = stringResource(MR.strings.reader_page_slider, currentPage, totalPages)

    fun scrub(y: Float) {
        if (size.height > 0) onPageIndexChange(ReaderShortcuts.pageIndexAt(y / size.height, totalPages))
    }

    Box(
        modifier = Modifier
            .size(width = minimalSize, height = height)
            .tvPageKeys(currentPage, totalPages, rightToLeft = false, onPageIndexChange, onPageIndexChangeFinished)
            .minimalGlass()
            .onSizeChanged { size = it }
            .semantics { contentDescription = description }
            .pointerInput(totalPages) {
                detectTapGestures(onTap = {
                    scrub(it.y)
                    onPageIndexChangeFinished()
                })
            }
            .pointerInput(totalPages) {
                detectVerticalDragGestures(
                    onDragStart = { scrub(it.y) },
                    onDragEnd = onPageIndexChangeFinished,
                    onDragCancel = onPageIndexChangeFinished,
                ) { change, _ ->
                    change.consume()
                    scrub(change.position.y)
                }
            },
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .fillMaxHeight(fill)
                .background(Color.White.copy(alpha = 0.92f)),
        )
        Column(
            modifier = Modifier.fillMaxSize().padding(vertical = 8.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.SpaceBetween,
        ) {
            Text(
                text = currentPage.toString(),
                fontSize = 11.sp,
                fontWeight = FontWeight.Bold,
                color = if (fill > 0.15f) Color(0xFF1C1C1E) else Color.White,
            )
            Text(text = totalPages.toString(), fontSize = 10.sp, color = Color.White.copy(alpha = 0.6f))
        }
    }
}

/** The horizontal page capsule along the bottom: the same look, running right to left when [rightToLeft]. */
@Composable
private fun HorizontalPageSlider(
    currentPage: Int,
    totalPages: Int,
    rightToLeft: Boolean,
    onPageIndexChange: (Int) -> Unit,
    onPageIndexChangeFinished: () -> Unit,
    modifier: Modifier = Modifier,
) {
    var size by remember { mutableStateOf(IntSize.Zero) }
    val fill = ReaderShortcuts.fillFraction(currentPage, totalPages)
    val description = stringResource(MR.strings.reader_page_slider, currentPage, totalPages)

    fun scrub(x: Float) {
        if (size.width <= 0) return
        val fraction = if (rightToLeft) 1f - x / size.width else x / size.width
        onPageIndexChange(ReaderShortcuts.pageIndexAt(fraction, totalPages))
    }

    Box(
        modifier = modifier
            .fillMaxWidth()
            .height(minimalSize)
            .tvPageKeys(currentPage, totalPages, rightToLeft, onPageIndexChange, onPageIndexChangeFinished)
            .minimalGlass()
            .onSizeChanged { size = it }
            .semantics { contentDescription = description }
            .pointerInput(totalPages, rightToLeft) {
                detectTapGestures(onTap = {
                    scrub(it.x)
                    onPageIndexChangeFinished()
                })
            }
            .pointerInput(totalPages, rightToLeft) {
                detectHorizontalDragGestures(
                    onDragStart = { scrub(it.x) },
                    onDragEnd = onPageIndexChangeFinished,
                    onDragCancel = onPageIndexChangeFinished,
                ) { change, _ ->
                    change.consume()
                    scrub(change.position.x)
                }
            },
    ) {
        Box(
            modifier = Modifier
                .align(if (rightToLeft) Alignment.CenterEnd else Alignment.CenterStart)
                .fillMaxHeight()
                .fillMaxWidth(fill)
                .background(Color.White.copy(alpha = 0.92f)),
        )
        Row(
            modifier = Modifier.fillMaxSize().padding(horizontal = 16.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            val current = @Composable {
                Text(
                    text = currentPage.toString(),
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Bold,
                    color = if (fill > 0.1f) Color(0xFF1C1C1E) else Color.White,
                )
            }
            val total = @Composable {
                Text(text = totalPages.toString(), fontSize = 10.sp, color = Color.White.copy(alpha = 0.6f))
            }
            if (rightToLeft) {
                total()
                current()
            } else {
                current()
                total()
            }
        }
    }
}

/**
 * On TV the page capsule takes focus when the controls open, and Left and Right step its page, the other way round
 * when [rightToLeft]: it is otherwise dragged by touch.
 */
@Composable
private fun Modifier.tvPageKeys(
    currentPage: Int,
    totalPages: Int,
    rightToLeft: Boolean,
    onPageIndexChange: (Int) -> Unit,
    onPageIndexChangeFinished: () -> Unit,
): Modifier {
    if (LocalDeviceCapabilities.current.supportsTouchGestures) return this
    var focused by remember { mutableStateOf(false) }
    return this
        .then(if (focused) Modifier.border(2.dp, MaterialTheme.colorScheme.onSurface, CircleShape) else Modifier)
        .then(tvInitialFocus())
        .onFocusChanged { focused = it.isFocused }
        .onKeyEvent { event ->
            val step = when (event.key) {
                Key.DirectionRight -> if (rightToLeft) -1 else 1
                Key.DirectionLeft -> if (rightToLeft) 1 else -1
                else -> return@onKeyEvent false
            }
            if (event.type == KeyEventType.KeyDown) {
                onPageIndexChange((currentPage - 1 + step).coerceIn(0, totalPages - 1))
            } else {
                onPageIndexChangeFinished()
            }
            true
        }
        .focusable()
}

/** The tiny "12 / 110" pill shown while the controls are hidden. */
@Composable
fun ReaderPagePill(
    currentPage: Int,
    totalPages: Int,
    modifier: Modifier = Modifier,
    spreadFirstPage: Int? = null,
) {
    Text(
        text = "${pageLabel(currentPage, spreadFirstPage)} / $totalPages",
        modifier = modifier
            .minimalGlass(CircleShape)
            .padding(horizontal = 10.dp, vertical = 3.dp),
        color = Color.White,
        fontSize = 11.sp,
        fontWeight = FontWeight.SemiBold,
    )
}

@Composable
fun ReaderShortcut.label(): String = stringResource(
    when (this) {
        ReaderShortcut.NONE -> MR.strings.none
        ReaderShortcut.STYLED_SCREENSHOT -> MR.strings.reader_shortcut_styled_screenshot
        ReaderShortcut.LONG_SCREENSHOT -> MR.strings.reader_shortcut_long_screenshot
        ReaderShortcut.BOOKMARK_PAGE -> MR.strings.reader_shortcut_bookmark_page
        ReaderShortcut.AUTO_SCROLL -> MR.strings.reader_shortcut_auto_scroll
        ReaderShortcut.SAVE_PAGE -> MR.strings.reader_shortcut_save_page
        ReaderShortcut.SHARE_PAGE -> MR.strings.reader_shortcut_share_page
        ReaderShortcut.CHAPTERS -> MR.strings.reader_shortcut_chapters
        ReaderShortcut.READING_MODE -> MR.strings.reader_shortcut_reading_mode
        ReaderShortcut.SLEEP_TIMER -> MR.strings.reader_shortcut_sleep_timer
        ReaderShortcut.NEXT_CHAPTER -> MR.strings.action_next_chapter
        ReaderShortcut.PREVIOUS_CHAPTER -> MR.strings.action_previous_chapter
        ReaderShortcut.CROP_BORDERS -> MR.strings.pref_crop_borders
    },
)

/** The label of a button under Settings, also the row of its picker. */
@Composable
fun MinimalAction.label(bookmarked: Boolean = false): String = when (this) {
    MinimalAction.ROTATION_LOCK -> stringResource(MR.strings.rotation_type)
    MinimalAction.CROP_BORDERS -> stringResource(MR.strings.pref_crop_borders)
    MinimalAction.BOOKMARK_CHAPTER ->
        stringResource(if (bookmarked) MR.strings.action_remove_bookmark else MR.strings.action_bookmark)
    else -> shortcut()?.label().orEmpty()
}

/** The Minimal button's icon; the chapter bookmark and the rotation lock change theirs with their state. */
fun MinimalAction.icon(
    orientation: ReaderOrientation? = null,
    on: Boolean = false,
): ImageVector = when (this) {
    MinimalAction.ROTATION_LOCK -> orientation?.icon ?: MaterialSymbols.Rounded.MobileRotate
    MinimalAction.CROP_BORDERS -> if (on) MaterialSymbols.Rounded.Crop else CustomMaterialSymbols.Rounded.CropOff
    MinimalAction.BOOKMARK_CHAPTER ->
        if (on) MaterialSymbols.RoundedFilled.Bookmark else MaterialSymbols.Rounded.Bookmark
    MinimalAction.BOOKMARK_PAGE -> MaterialSymbols.Rounded.BookmarkAdd
    MinimalAction.READING_MODE -> CustomMaterialSymbols.Rounded.ReaderRightToLeft
    MinimalAction.CHAPTERS -> MaterialSymbols.Rounded.FormatListNumbered
    MinimalAction.SLEEP_TIMER -> MaterialSymbols.Rounded.Bedtime
    MinimalAction.AUTO_SCROLL ->
        if (on) MaterialSymbols.RoundedFilled.Pause else MaterialSymbols.RoundedFilled.PlayArrow
    MinimalAction.SHARE_PAGE -> MaterialSymbols.Rounded.Share
    MinimalAction.SAVE_PAGE -> MaterialSymbols.Rounded.Download
    MinimalAction.STYLED_SCREENSHOT -> CustomMaterialSymbols.Rounded.ScreenshotFrame
    MinimalAction.LONG_SCREENSHOT -> CustomMaterialSymbols.Rounded.ReaderLongStrip
}

/** The shortcut action behind a button, or null for the ones that are not shortcuts. */
fun MinimalAction.shortcut(): ReaderShortcut? = when (this) {
    MinimalAction.BOOKMARK_PAGE -> ReaderShortcut.BOOKMARK_PAGE
    MinimalAction.READING_MODE -> ReaderShortcut.READING_MODE
    MinimalAction.CHAPTERS -> ReaderShortcut.CHAPTERS
    MinimalAction.SLEEP_TIMER -> ReaderShortcut.SLEEP_TIMER
    MinimalAction.AUTO_SCROLL -> ReaderShortcut.AUTO_SCROLL
    MinimalAction.SHARE_PAGE -> ReaderShortcut.SHARE_PAGE
    MinimalAction.SAVE_PAGE -> ReaderShortcut.SAVE_PAGE
    MinimalAction.STYLED_SCREENSHOT -> ReaderShortcut.STYLED_SCREENSHOT
    MinimalAction.LONG_SCREENSHOT -> ReaderShortcut.LONG_SCREENSHOT
    MinimalAction.ROTATION_LOCK, MinimalAction.CROP_BORDERS, MinimalAction.BOOKMARK_CHAPTER -> null
}

@Composable
fun ShortcutGesture.label(): String = stringResource(
    when (this) {
        ShortcutGesture.LONG_PRESS -> MR.strings.reader_shortcut_long_press
        ShortcutGesture.DOUBLE_TAP -> MR.strings.reader_shortcut_double_tap
        ShortcutGesture.SWIPE_RIGHT -> MR.strings.reader_shortcut_swipe_right
        ShortcutGesture.SWIPE_LEFT -> MR.strings.reader_shortcut_swipe_left
    },
)
