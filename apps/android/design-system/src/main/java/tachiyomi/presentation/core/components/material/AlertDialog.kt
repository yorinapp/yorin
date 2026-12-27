package tachiyomi.presentation.core.components.material

import androidx.compose.foundation.LocalIndication
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ProvideTextStyle
import androidx.compose.material3.Surface
import androidx.compose.material3.VerticalDivider
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import tachiyomi.presentation.core.components.TvPanelDialog
import tachiyomi.presentation.core.theme.separator
import yorin.designsystem.theme.YorinFocusTokens
import yorin.designsystem.theme.isDpadInput

/**
 * The iOS alert on touch devices, and the TV side panel dialog on D-pad devices. Drop-in for Material's
 * `AlertDialog`: the call sites only swap the import.
 */
@Composable
fun AlertDialog(
    onDismissRequest: () -> Unit,
    confirmButton: @Composable () -> Unit,
    modifier: Modifier = Modifier,
    dismissButton: (@Composable () -> Unit)? = null,
    neutralButton: (@Composable () -> Unit)? = null,
    isDestructive: Boolean = false,
    icon: (@Composable () -> Unit)? = null,
    title: (@Composable () -> Unit)? = null,
    text: (@Composable () -> Unit)? = null,
    shape: Shape = IosAlertShape,
    containerColor: Color = MaterialTheme.colorScheme.surfaceContainerHigh,
    properties: DialogProperties = DialogProperties(),
) {
    if (isDpadInput) {
        TvPanelDialog(onDismissRequest = onDismissRequest, modifier = modifier, properties = properties) {
            val colors = MaterialTheme.colorScheme
            icon?.let {
                CompositionLocalProvider(LocalContentColor provides colors.secondary) {
                    Box(Modifier.padding(IconPadding)) { it() }
                }
            }
            title?.let {
                CompositionLocalProvider(LocalContentColor provides colors.onSurface) {
                    ProvideTextStyle(MaterialTheme.typography.headlineSmall, it)
                }
            }
            text?.let {
                CompositionLocalProvider(LocalContentColor provides colors.onSurfaceVariant) {
                    ProvideTextStyle(MaterialTheme.typography.bodyLarge) {
                        Box(Modifier.weight(1f, fill = false).padding(top = 16.dp)) { it() }
                    }
                }
            }
            TvDialogButtons(confirmButton, dismissButton, neutralButton, isDestructive)
        }
        return
    }
    Dialog(
        onDismissRequest = onDismissRequest,
        properties = DialogProperties(
            dismissOnBackPress = properties.dismissOnBackPress,
            dismissOnClickOutside = properties.dismissOnClickOutside,
            securePolicy = properties.securePolicy,
            usePlatformDefaultWidth = false,
        ),
    ) {
        Surface(
            modifier = modifier
                .padding(horizontal = 24.dp)
                .sizeIn(minWidth = AlertMinWidth, maxWidth = AlertMaxWidth),
            shape = shape,
            color = containerColor,
            tonalElevation = 0.dp,
            shadowElevation = 12.dp,
        ) {
            Column {
                Column(
                    modifier = Modifier
                        .weight(weight = 1f, fill = false)
                        .fillMaxWidth()
                        .padding(horizontal = 16.dp)
                        .padding(top = 20.dp, bottom = 20.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    icon?.let {
                        CompositionLocalProvider(LocalContentColor provides MaterialTheme.colorScheme.primary) {
                            Box(Modifier.padding(bottom = 8.dp)) { it() }
                        }
                    }
                    title?.let {
                        CompositionLocalProvider(LocalContentColor provides MaterialTheme.colorScheme.onSurface) {
                            ProvideTextStyle(
                                MaterialTheme.typography.titleMedium.copy(textAlign = TextAlign.Center),
                            ) {
                                Box(Modifier.padding(bottom = if (text != null) 4.dp else 0.dp)) { it() }
                            }
                        }
                    }
                    text?.let {
                        CompositionLocalProvider(LocalContentColor provides MaterialTheme.colorScheme.onSurface) {
                            ProvideTextStyle(
                                MaterialTheme.typography.bodySmall.copy(textAlign = TextAlign.Center),
                            ) {
                                Box { it() }
                            }
                        }
                    }
                }
                HorizontalDivider(thickness = 0.5.dp, color = MaterialTheme.colorScheme.separator)
                IosAlertButtonRow(confirmButton, dismissButton, neutralButton, isDestructive)
            }
        }
    }
}

@Composable
private fun IosAlertButtonRow(
    confirm: @Composable () -> Unit,
    dismiss: (@Composable () -> Unit)?,
    neutral: (@Composable () -> Unit)?,
    isDestructive: Boolean,
) {
    val confirmColor = if (isDestructive) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.primary
    if (neutral != null) {
        Column(Modifier.fillMaxWidth()) {
            IosAlertButtonCell(Modifier.fillMaxWidth(), FontWeight.SemiBold, confirmColor, confirm)
            HorizontalDivider(thickness = 0.5.dp, color = MaterialTheme.colorScheme.separator)
            IosAlertButtonCell(Modifier.fillMaxWidth(), FontWeight.Normal, MaterialTheme.colorScheme.primary, neutral)
            if (dismiss != null) {
                HorizontalDivider(thickness = 0.5.dp, color = MaterialTheme.colorScheme.separator)
                IosAlertButtonCell(
                    Modifier.fillMaxWidth(),
                    FontWeight.Normal,
                    MaterialTheme.colorScheme.primary,
                    dismiss,
                )
            }
        }
        return
    }
    Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min)) {
        if (dismiss != null) {
            IosAlertButtonCell(Modifier.weight(1f), FontWeight.Normal, MaterialTheme.colorScheme.primary, dismiss)
            VerticalDivider(
                modifier = Modifier.fillMaxHeight(),
                thickness = 0.5.dp,
                color = MaterialTheme.colorScheme.separator,
            )
        }
        IosAlertButtonCell(Modifier.weight(1f), FontWeight.SemiBold, confirmColor, confirm)
    }
}

@Composable
private fun IosAlertButtonCell(
    modifier: Modifier,
    weight: FontWeight,
    color: Color,
    content: @Composable () -> Unit,
) {
    Box(
        modifier = modifier.heightIn(min = 48.dp),
        contentAlignment = Alignment.Center,
        propagateMinConstraints = true,
    ) {
        MaterialTheme(colorScheme = MaterialTheme.colorScheme.copy(primary = color)) {
            CompositionLocalProvider(LocalContentColor provides color) {
                ProvideTextStyle(MaterialTheme.typography.titleMedium.copy(fontWeight = weight), content)
            }
        }
    }
}

@Composable
fun AlertDialogContent(
    buttons: @Composable () -> Unit,
    modifier: Modifier = Modifier,
    icon: (@Composable () -> Unit)? = null,
    title: (@Composable () -> Unit)? = null,
    text: @Composable () -> Unit,
) {
    AlertDialogContent(
        modifier = modifier,
        icon = icon,
        title = title,
        content = {
            Column {
                CompositionLocalProvider(
                    LocalContentColor provides MaterialTheme.colorScheme.onSurface,
                ) {
                    ProvideTextStyle(MaterialTheme.typography.bodySmall) {
                        Box(
                            Modifier
                                .weight(weight = 1f, fill = false)
                                .padding(horizontal = DialogPadding)
                                .padding(TextPadding)
                                .align(Alignment.CenterHorizontally),
                        ) {
                            text()
                        }
                    }
                }

                HorizontalDivider(thickness = 0.5.dp, color = MaterialTheme.colorScheme.separator)
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 8.dp, vertical = 4.dp),
                    contentAlignment = Alignment.CenterEnd,
                ) {
                    CompositionLocalProvider(
                        LocalContentColor provides MaterialTheme.colorScheme.primary,
                    ) {
                        ProvideTextStyle(value = MaterialTheme.typography.titleMedium, content = buttons)
                    }
                }
            }
        },
    )
}

@Composable
fun AlertDialogContent(
    modifier: Modifier = Modifier,
    icon: (@Composable () -> Unit)? = null,
    title: (@Composable () -> Unit)? = null,
    content: @Composable (ColumnScope.() -> Unit)? = null,
) {
    Column(
        modifier = modifier
            .sizeIn(minWidth = MinWidth, maxWidth = MaxWidth),
    ) {
        if (icon != null || title != null) {
            Column(
                modifier = Modifier
                    .padding(
                        start = DialogPadding,
                        top = 20.dp,
                        end = DialogPadding,
                    )
                    .fillMaxWidth(),
            ) {
                icon?.let {
                    CompositionLocalProvider(
                        LocalContentColor provides MaterialTheme.colorScheme.secondary,
                    ) {
                        Box(
                            Modifier
                                .padding(IconPadding)
                                .align(Alignment.CenterHorizontally),
                        ) {
                            icon()
                        }
                    }
                }
                title?.let {
                    CompositionLocalProvider(
                        LocalContentColor provides MaterialTheme.colorScheme.onSurface,
                    ) {
                        val textStyle = MaterialTheme.typography.titleMedium
                        ProvideTextStyle(textStyle) {
                            Box(
                                Modifier
                                    .padding(TitlePadding)
                                    .align(Alignment.CenterHorizontally),
                            ) {
                                title()
                            }
                        }
                    }
                }
            }
        }
        content?.invoke(this)
    }
}

@Composable
private fun TvDialogButtons(
    confirmButton: @Composable () -> Unit,
    dismissButton: (@Composable () -> Unit)?,
    neutralButton: (@Composable () -> Unit)?,
    isDestructive: Boolean,
) {
    val colors = MaterialTheme.colorScheme
    val indication = LocalIndication.current
    val confirmPrimary = if (isDestructive) colors.error else colors.onSurface
    MaterialTheme(colorScheme = colors.copy(primary = colors.onSurface, onPrimary = YorinFocusTokens.FocusContent)) {
        CompositionLocalProvider(LocalIndication provides indication) {
            FlowRow(
                Modifier.padding(top = 24.dp),
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                if (isDestructive) {
                    MaterialTheme(colorScheme = colors.copy(primary = confirmPrimary, onPrimary = colors.onError)) {
                        CompositionLocalProvider(LocalIndication provides indication) {
                            confirmButton()
                        }
                    }
                } else {
                    confirmButton()
                }
                neutralButton?.invoke()
                dismissButton?.invoke()
            }
        }
    }
}

// Paddings for each of the dialog's parts.
private val DialogPadding = 16.dp
private val IconPadding = PaddingValues(bottom = 8.dp)
private val TitlePadding = PaddingValues(bottom = 8.dp)
private val TextPadding = PaddingValues(bottom = 20.dp)

private val MinWidth = 270.dp
private val MaxWidth = 560.dp

private val IosAlertShape = RoundedCornerShape(14.dp)
private val AlertMinWidth = 270.dp
private val AlertMaxWidth = 340.dp
