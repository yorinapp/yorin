package eu.kanade.presentation.components

import androidx.compose.foundation.background
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.input.TextFieldLineLimits
import androidx.compose.foundation.text.input.clearText
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import androidx.compose.material3.Badge
import androidx.compose.material3.BadgedBox
import androidx.compose.material3.CenterAlignedTopAppBar
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LargeTopAppBar
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.PlainTooltip
import androidx.compose.material3.ProvideTextStyle
import androidx.compose.material3.Text
import androidx.compose.material3.TextFieldDefaults
import androidx.compose.material3.TooltipAnchorPosition
import androidx.compose.material3.TooltipBox
import androidx.compose.material3.TooltipDefaults.rememberTooltipPositionProvider
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.material3.TopAppBarScrollBehavior
import androidx.compose.material3.rememberTooltipState
import androidx.compose.material3.rememberTopAppBarState
import androidx.compose.material3.surfaceColorAtElevation
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.focus.FocusDirection
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.flow.drop
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.automirroredrounded.ArrowBackIosNew
import mihon.icons.materialsymbols.rounded.Add
import mihon.icons.materialsymbols.rounded.Close
import mihon.icons.materialsymbols.rounded.MoreHoriz
import mihon.icons.materialsymbols.rounded.Search
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.IosSearchField
import tachiyomi.presentation.core.components.material.TvSafeInsets
import tachiyomi.presentation.core.components.material.adaptiveAppBarWindowInsets
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.iosGlassCapsule
import tachiyomi.presentation.core.util.adaptiveKeyboardOptions
import tachiyomi.presentation.core.util.clearFocusOnSoftKeyboardHide
import tachiyomi.presentation.core.util.runOnEnterKeyPressed
import tachiyomi.presentation.core.util.secondaryItemAlpha
import tachiyomi.presentation.core.util.showSoftKeyboard
import yorin.designsystem.theme.LocalDeviceCapabilities
import kotlin.math.roundToInt

@Composable
fun AppBar(
    title: String?,

    modifier: Modifier = Modifier,
    backgroundColor: Color? = null,
    // Text
    subtitle: String? = null,
    // Up button
    navigateUp: (() -> Unit)? = null,
    navigationIcon: ImageVector? = null,
    // Menu
    actions: @Composable RowScope.() -> Unit = {},
    // Action mode
    actionModeCounter: Int = 0,
    onCancelActionMode: () -> Unit = {},
    actionModeActions: @Composable RowScope.() -> Unit = {},

    scrollBehavior: TopAppBarScrollBehavior? = null,
    largeTitle: Boolean = false,
    bottomContent: (@Composable () -> Unit)? = null,
    startTitle: Boolean = false,
    /** Drawn right after the title, such as a source's language button. */
    titleExtra: (@Composable () -> Unit)? = null,
) {
    val isActionMode by remember(actionModeCounter) {
        derivedStateOf { actionModeCounter > 0 }
    }

    AppBar(
        modifier = modifier,
        backgroundColor = backgroundColor,
        titleContent = {
            if (isActionMode) {
                AppBarTitle(actionModeCounter.toString(), centered = !startTitle)
            } else {
                TitleWithExtra(titleExtra) { AppBarTitle(title, it, subtitle, centered = !startTitle) }
            }
        },
        navigateUp = navigateUp,
        navigationIcon = navigationIcon,
        actions = {
            if (isActionMode) {
                actionModeActions()
            } else {
                actions()
            }
        },
        isActionMode = isActionMode,
        onCancelActionMode = onCancelActionMode,
        scrollBehavior = scrollBehavior,
        largeTitle = largeTitle,
        bottomContent = bottomContent,
        startTitle = startTitle,
    )
}

@Composable
fun AppBar(
    // Title
    titleContent: @Composable () -> Unit,

    modifier: Modifier = Modifier,
    backgroundColor: Color? = null,
    // Up button
    navigateUp: (() -> Unit)? = null,
    navigationIcon: ImageVector? = null,
    // Menu
    actions: @Composable RowScope.() -> Unit = {},
    // Action mode
    isActionMode: Boolean = false,
    onCancelActionMode: () -> Unit = {},

    scrollBehavior: TopAppBarScrollBehavior? = null,
    largeTitle: Boolean = false,
    bottomContent: (@Composable () -> Unit)? = null,
    // A series or manga title reads from the start; other inline titles sit in the centre as iOS's do.
    startTitle: Boolean = false,
) {
    val glass = backgroundColor != Color.Transparent
    val leading = LocalAppBarLeading.current
    val glassActions: @Composable RowScope.() -> Unit = {
        // iOS 26 bar buttons: grouped on one floating glass capsule.
        Row(
            modifier = if (glass) Modifier.padding(end = 8.dp).iosGlassCapsule() else Modifier,
            verticalAlignment = Alignment.CenterVertically,
            content = actions,
        )
    }
    val dpad = LocalDeviceCapabilities.current.isDpad
    val navigationIconContent: @Composable () -> Unit = {
        if (isActionMode) {
            IconButton(onClick = onCancelActionMode) {
                Icon(
                    imageVector = MaterialSymbols.Rounded.Close,
                    contentDescription = stringResource(MR.strings.action_cancel),
                )
            }
        } else if (navigateUp != null && (!dpad || navigationIcon != null)) {
            IconButton(
                onClick = navigateUp,
                modifier = if (glass) Modifier.padding(start = 8.dp).iosGlassCapsule() else Modifier,
            ) {
                UpIcon(navigationIcon = navigationIcon)
            }
        } else {
            leading?.invoke()
        }
    }
    val containerColor = backgroundColor ?: MaterialTheme.colorScheme.surfaceColorAtElevation(
        elevation = if (isActionMode) 3.dp else 0.dp,
    )
    // iOS tints bar buttons with the accent colour; on TV they are white, as the TV pages' icons, and the accent
    // marks what is selected.
    val barButtons = if (dpad) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.primary
    val colors = TopAppBarDefaults.topAppBarColors(
        containerColor = containerColor,
        // On TV a bar that tints under scrolled content reads as a box on the plain TV background.
        scrolledContainerColor = if (bottomContent != null || dpad) {
            containerColor
        } else {
            MaterialTheme.colorScheme.surfaceContainer
        },
        navigationIconContentColor = barButtons,
        actionIconContentColor = barButtons,
    )
    val windowInsets = adaptiveAppBarWindowInsets
    Column(
        modifier = if (bottomContent != null) modifier.background(containerColor) else modifier,
    ) {
        if (largeTitle && !isActionMode) {
            LargeTopAppBar(
                navigationIcon = navigationIconContent,
                title = {
                    // The bar draws the title twice, large and collapsed; iOS sets the large one at 34 bold.
                    val style = LocalTextStyle.current
                    val large = style.fontSize.value >= 24f
                    ProvideTextStyle(
                        if (large) {
                            style.copy(fontSize = 34.sp, lineHeight = 41.sp, fontWeight = FontWeight.Bold)
                        } else {
                            style.copy(fontWeight = FontWeight.SemiBold)
                        },
                    ) {
                        // Collapsed into the bar the title is centred, as iOS's inline title.
                        if (large) {
                            titleContent()
                        } else {
                            Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) { titleContent() }
                        }
                    }
                },
                actions = glassActions,
                expandedHeight = LargeTitleExpandedHeight,
                windowInsets = windowInsets,
                colors = colors,
                scrollBehavior = scrollBehavior,
            )
        } else if (startTitle) {
            TopAppBar(
                navigationIcon = navigationIconContent,
                title = {
                    ProvideTextStyle(
                        LocalTextStyle.current.merge(MaterialTheme.typography.titleMedium),
                    ) {
                        // Clear of the glass back button's edge.
                        Box(Modifier.padding(start = 6.dp)) { titleContent() }
                    }
                },
                actions = glassActions,
                windowInsets = windowInsets,
                colors = colors,
                scrollBehavior = scrollBehavior,
            )
        } else {
            // iOS inline navigation bar: the semibold 17 title sits in the centre of the bar.
            CenterAlignedTopAppBar(
                navigationIcon = navigationIconContent,
                title = {
                    ProvideTextStyle(
                        LocalTextStyle.current.merge(MaterialTheme.typography.titleMedium),
                        titleContent,
                    )
                },
                actions = glassActions,
                windowInsets = windowInsets,
                colors = colors,
                scrollBehavior = scrollBehavior,
            )
        }
        if (bottomContent != null && dpad) {
            Box(Modifier.windowInsetsPadding(TvSafeInsets.only(WindowInsetsSides.Horizontal))) { bottomContent() }
        } else if (bottomContent != null) {
            // Under a large title the field folds away with the title, as iOS's search field does.
            val fold = if (largeTitle && !isActionMode) scrollBehavior?.state else null
            Box(
                modifier = if (fold == null) {
                    Modifier
                } else {
                    Modifier
                        .clipToBounds()
                        .layout { measurable, constraints ->
                            val placeable = measurable.measure(constraints)
                            val shown = (placeable.height * (1f - fold.collapsedFraction)).roundToInt()
                            layout(placeable.width, shown) { placeable.place(0, shown - placeable.height) }
                        }
                        .graphicsLayer { alpha = 1f - fold.collapsedFraction }
                },
            ) { bottomContent() }
        }
    }
}

/** Content for the leading slot of tab-root bars without an up button, such as the media mode chip. */
val LocalAppBarLeading = staticCompositionLocalOf<(@Composable () -> Unit)?> { null }

/** Scroll behaviour of a tab root's large title: it collapses into the bar as the content scrolls. */
@Composable
fun tabRootScrollBehavior(): TopAppBarScrollBehavior =
    TopAppBarDefaults.exitUntilCollapsedScrollBehavior(rememberTopAppBarState())

/** Height of a tab root's bar with its iOS large title. */
private val LargeTitleExpandedHeight = 116.dp

/** [title] with [extra] after it; the title gives up the room first. */
@Composable
fun TitleWithExtra(extra: (@Composable () -> Unit)?, title: @Composable (Modifier) -> Unit) {
    if (extra == null) {
        title(Modifier)
    } else {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            title(Modifier.weight(1f, fill = false))
            extra()
        }
    }
}

@Composable
fun AppBarTitle(
    title: String?,
    modifier: Modifier = Modifier,
    subtitle: String? = null,
    centered: Boolean = true,
) {
    val align = if (centered) TextAlign.Center else TextAlign.Start
    Column(
        modifier = modifier,
        horizontalAlignment = if (centered) Alignment.CenterHorizontally else Alignment.Start,
    ) {
        title?.let {
            Text(
                text = it,
                textAlign = align,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        subtitle?.let {
            // A footnote under the title as iOS stacks it. It ends in an ellipsis: a marquee in the centred bar ran
            // under the bar's buttons and was clipped at both edges.
            Text(
                text = it,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                textAlign = align,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

/** The iOS trailing "+" bar button: what a floating action button did on the old Material screens. */
@Composable
fun AddBarButton(
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    contentDescription: String = stringResource(MR.strings.action_add),
) {
    IconButton(onClick = onClick, modifier = modifier) {
        Icon(MaterialSymbols.Rounded.Add, contentDescription = contentDescription)
    }
}

@Composable
fun AppBarActions(
    actions: List<AppBar.AppBarAction>,
) {
    var showMenu by remember { mutableStateOf(false) }

    actions.filterIsInstance<AppBar.Action>().map {
        TooltipBox(
            positionProvider = rememberTooltipPositionProvider(TooltipAnchorPosition.Above),
            tooltip = {
                PlainTooltip {
                    Text(it.title)
                }
            },
            state = rememberTooltipState(),
            focusable = false,
        ) {
            IconButton(
                onClick = it.onClick,
                enabled = it.enabled,
            ) {
                BadgedBox(
                    badge = {
                        if (it.badge) Badge()
                    },
                ) {
                    Icon(
                        imageVector = it.icon,
                        tint = it.iconTint ?: LocalContentColor.current,
                        contentDescription = it.title,
                    )
                }
            }
        }
    }

    val overflowActions = actions.filterIsInstance<AppBar.OverflowAction>()
    if (overflowActions.isNotEmpty()) {
        val tooltip = rememberTooltipState()
        // Shown while the button has D-pad focus, which the open menu doesn't take: it would sit over the menu
        LaunchedEffect(showMenu) {
            if (showMenu) tooltip.dismiss()
        }
        TooltipBox(
            positionProvider = rememberTooltipPositionProvider(TooltipAnchorPosition.Above),
            tooltip = {
                PlainTooltip {
                    Text(stringResource(MR.strings.action_menu_overflow_description))
                }
            },
            state = tooltip,
            focusable = false,
        ) {
            IconButton(
                onClick = { showMenu = !showMenu },
            ) {
                Icon(
                    MaterialSymbols.Rounded.MoreHoriz,
                    contentDescription = stringResource(MR.strings.action_menu_overflow_description),
                )
            }
        }

        DropdownMenu(
            expanded = showMenu,
            onDismissRequest = { showMenu = false },
        ) {
            overflowActions.map {
                DropdownMenuItem(
                    onClick = {
                        it.onClick()
                        showMenu = false
                    },
                    text = { Text(it.title, fontWeight = FontWeight.Normal) },
                    leadingIcon = it.icon?.let { icon -> { MenuIcon(icon) } },
                )
            }
        }
    }
}

/**
 * @param searchEnabled Set to false if you don't want to show search action.
 * @param searchQuery If null, use normal toolbar.
 * @param placeholderText If null, [MR.strings.action_search_hint] is used.
 */
@Composable
fun SearchToolbar(
    searchQuery: String?,
    onChangeSearchQuery: (String?) -> Unit,
    modifier: Modifier = Modifier,
    titleContent: @Composable () -> Unit = {},
    navigateUp: (() -> Unit)? = null,
    searchEnabled: Boolean = true,
    placeholderText: String? = null,
    onSearch: (String) -> Unit = {},
    onClickCloseSearch: () -> Unit = { onChangeSearchQuery(null) },
    actions: @Composable RowScope.() -> Unit = {},
    scrollBehavior: TopAppBarScrollBehavior? = null,
    interactionSource: MutableInteractionSource = remember { MutableInteractionSource() },
    largeTitle: Boolean = false,
    /** The iOS field under an inline title, in place of the magnifier ([largeTitle] bars always have it). */
    searchFieldUnderTitle: Boolean = false,
    bottomContent: (@Composable () -> Unit)? = null,
) {
    // iOS keeps the search field under the title instead of a magnifier in the bar.
    val searchUnderTitle = (largeTitle || searchFieldUnderTitle) && searchEnabled
    val focusRequester = remember { FocusRequester() }
    val searchFieldState = rememberTextFieldState(searchQuery.orEmpty())
    val currentOnChangeSearchQuery by rememberUpdatedState(onChangeSearchQuery)
    val searchOpen by rememberUpdatedState(searchQuery != null)

    LaunchedEffect(searchFieldState) {
        snapshotFlow { searchFieldState.text.toString() }
            .drop(1)
            .collect { if (searchOpen) currentOnChangeSearchQuery(it) }
    }
    LaunchedEffect(searchQuery) {
        when {
            searchQuery == null -> searchFieldState.clearText()
            searchQuery != searchFieldState.text.toString() -> {
                searchFieldState.setTextAndPlaceCursorAtEnd(searchQuery)
            }
        }
    }

    AppBar(
        modifier = modifier,
        titleContent = {
            if (searchQuery == null) return@AppBar titleContent()

            val keyboardController = LocalSoftwareKeyboardController.current
            val focusManager = LocalFocusManager.current
            val dpad = LocalDeviceCapabilities.current.isDpad

            val searchAndClearFocus: () -> Unit = f@{
                val query = searchFieldState.text.toString()
                if (query.isBlank()) return@f
                onSearch(query)
                // On a TV the field keeps focus: with it cleared the remote would do nothing
                if (!dpad) focusManager.clearFocus()
                keyboardController?.hide()
                if (!dpad) focusManager.moveFocus(FocusDirection.Next)
            }

            BasicTextField(
                state = searchFieldState,
                modifier = Modifier
                    .fillMaxWidth()
                    .focusRequester(focusRequester)
                    .runOnEnterKeyPressed(action = searchAndClearFocus)
                    .showSoftKeyboard(remember { !dpad && searchQuery.isEmpty() })
                    .clearFocusOnSoftKeyboardHide(),
                textStyle = MaterialTheme.typography.titleMedium.copy(
                    color = MaterialTheme.colorScheme.onBackground,
                    fontWeight = FontWeight.Normal,
                    fontSize = 18.sp,
                ),
                keyboardOptions = adaptiveKeyboardOptions(imeAction = ImeAction.Search),
                onKeyboardAction = { searchAndClearFocus() },
                lineLimits = TextFieldLineLimits.SingleLine,
                cursorBrush = SolidColor(MaterialTheme.colorScheme.onBackground),
                interactionSource = interactionSource,
                decorator = TextFieldDefaults.decorator(
                    state = searchFieldState,
                    enabled = true,
                    lineLimits = TextFieldLineLimits.SingleLine,
                    outputTransformation = null,
                    interactionSource = interactionSource,
                    placeholder = {
                        Text(
                            modifier = Modifier.secondaryItemAlpha(),
                            text = (placeholderText ?: stringResource(MR.strings.action_search_hint)),
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            style = MaterialTheme.typography.titleMedium.copy(
                                fontSize = 18.sp,
                                fontWeight = FontWeight.Normal,
                            ),
                        )
                    },
                    container = {},
                ),
            )
        },
        navigateUp = if (searchQuery == null) navigateUp else onClickCloseSearch,
        actions = {
            key("search") {
                val onClick = { onChangeSearchQuery("") }

                if (!searchEnabled || (searchUnderTitle && searchQuery == null)) {
                    // Don't show search action
                } else if (searchQuery == null) {
                    TooltipBox(
                        positionProvider = rememberTooltipPositionProvider(TooltipAnchorPosition.Above),
                        tooltip = {
                            PlainTooltip {
                                Text(stringResource(MR.strings.action_search))
                            }
                        },
                        state = rememberTooltipState(),
                        focusable = false,
                    ) {
                        IconButton(
                            onClick = onClick,
                        ) {
                            Icon(
                                MaterialSymbols.Rounded.Search,
                                contentDescription = stringResource(MR.strings.action_search),
                            )
                        }
                    }
                } else if (searchQuery.isNotEmpty()) {
                    TooltipBox(
                        positionProvider = rememberTooltipPositionProvider(TooltipAnchorPosition.Above),
                        tooltip = {
                            PlainTooltip {
                                Text(stringResource(MR.strings.action_reset))
                            }
                        },
                        state = rememberTooltipState(),
                        focusable = false,
                    ) {
                        IconButton(
                            onClick = {
                                searchFieldState.clearText()
                                onClick()
                                focusRequester.requestFocus()
                            },
                        ) {
                            Icon(
                                MaterialSymbols.Rounded.Close,
                                contentDescription = stringResource(MR.strings.action_reset),
                            )
                        }
                    }
                }
            }

            key("actions") { actions() }
        },
        isActionMode = false,
        scrollBehavior = scrollBehavior,
        largeTitle = largeTitle && searchQuery == null,
        bottomContent = if (searchUnderTitle && searchQuery == null) {
            {
                Column {
                    IosSearchField(
                        query = "",
                        onQueryChange = {},
                        placeholder = placeholderText ?: stringResource(MR.strings.action_search_hint),
                        onClick = { onChangeSearchQuery("") },
                    )
                    bottomContent?.invoke()
                }
            }
        } else {
            bottomContent
        },
    )
}

@Composable
fun UpIcon(
    modifier: Modifier = Modifier,
    navigationIcon: ImageVector? = null,
) {
    val icon = navigationIcon
        ?: MaterialSymbols.AutoMirroredRounded.ArrowBackIosNew
    Icon(
        imageVector = icon,
        contentDescription = stringResource(MR.strings.action_bar_up_description),
        modifier = modifier,
    )
}

sealed interface AppBar {
    sealed interface AppBarAction

    data class Action(
        val title: String,
        val icon: ImageVector,
        val iconTint: Color? = null,
        val onClick: () -> Unit,
        val enabled: Boolean = true,
        /** A dot on the icon: something behind it needs attention. */
        val badge: Boolean = false,
    ) : AppBarAction

    data class OverflowAction(
        val title: String,
        val icon: ImageVector? = null,
        val onClick: () -> Unit,
    ) : AppBarAction
}
