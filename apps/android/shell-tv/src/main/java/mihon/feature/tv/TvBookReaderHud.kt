package mihon.feature.tv

import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.Text
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.tvRow
import java.text.NumberFormat

@Composable
fun TvBookReaderChrome(
    bookAndVolume: String,
    chapterTitle: String,
    progress: Float,
    minutesLeft: Int,
    onContents: () -> Unit,
    onTextSize: () -> Unit,
    onTheme: () -> Unit,
    onReadAloud: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val textSizeFocus = remember { FocusRequester() }
    LaunchedEffect(Unit) {
        withFrameNanos {}
        textSizeFocus.requestFocus()
    }
    val fraction = progress.coerceIn(0f, 1f)
    val percent = NumberFormat.getPercentInstance().format(fraction)
    val remaining = if (minutesLeft > 0) {
        stringResource(MR.strings.novels_time_minutes, minutesLeft)
    } else {
        stringResource(MR.strings.novels_time_under_minute)
    }
    Column(
        modifier.fillMaxSize().padding(horizontal = 64.dp, vertical = 36.dp),
        verticalArrangement = Arrangement.SpaceBetween,
    ) {
        Column {
            Text(
                text = bookAndVolume,
                style = TvType.Label,
                color = TvPalette.TextSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                text = chapterTitle,
                style = TvType.PanelTitle,
                fontSize = 24.sp,
                color = TvPalette.TextPrimary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        Row(
            Modifier.fillMaxWidth().tvRow().padding(bottom = 8.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            TvPillButton(
                label = stringResource(MR.strings.tvui_book_contents),
                modifier = Modifier.height(50.dp),
                onClick = onContents,
            )
            TvHudTrack(
                fraction = fraction,
                accent = TvModeAccents.Books,
                modifier = Modifier.weight(1f),
                showThumb = false,
            )
            Text(
                text = "$percent · " + stringResource(MR.strings.novels_in_chapter, remaining),
                style = TvType.Label,
                color = TvPalette.TextSecondary,
                modifier = Modifier.widthIn(max = 264.dp),
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
            TvPillButton(
                label = stringResource(MR.strings.tvui_book_text_size),
                modifier = Modifier.focusRequester(textSizeFocus).height(50.dp),
                onClick = onTextSize,
            )
            TvPillButton(
                label = stringResource(MR.strings.tvui_book_theme),
                modifier = Modifier.height(50.dp),
                onClick = onTheme,
            )
            TvPillButton(
                label = stringResource(MR.strings.tvui_book_read_aloud),
                modifier = Modifier.height(50.dp),
                onClick = onReadAloud,
            )
        }
    }
}

@Composable
internal fun TvBookReaderShowcase(
    bookAndVolume: String,
    chapterTitle: String,
    leftColumn: String,
    rightColumn: String,
    progress: Float = 0.46f,
    minutesLeft: Int = 9,
) {
    Box(Modifier.fillMaxSize().background(TvPalette.Ground)) {
        Row(
            Modifier.fillMaxSize().padding(horizontal = 140.dp, vertical = 142.dp),
            horizontalArrangement = Arrangement.spacedBy(80.dp),
        ) {
            for (column in listOf(leftColumn, rightColumn)) {
                Text(
                    text = column,
                    modifier = Modifier.weight(1f),
                    color = TvPalette.TextPrimary,
                    fontFamily = FontFamily.Serif,
                    fontSize = 22.sp,
                    lineHeight = 34.sp,
                    fontWeight = FontWeight.Medium,
                )
            }
        }
        TvBookReaderChrome(
            bookAndVolume = bookAndVolume,
            chapterTitle = chapterTitle,
            progress = progress,
            minutesLeft = minutesLeft,
            onContents = {},
            onTextSize = {},
            onTheme = {},
            onReadAloud = {},
        )
    }
}

@Composable
internal fun TvHudActions(content: @Composable RowScope.() -> Unit) {
    Row(
        Modifier
            .fillMaxWidth()
            .padding(horizontal = 54.dp)
            .horizontalScroll(rememberScrollState())
            .tvRow()
            .padding(10.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.CenterVertically,
        content = content,
    )
}

@Composable
internal fun TvHudTrack(
    fraction: Float,
    accent: Color,
    modifier: Modifier = Modifier,
    focused: Boolean = false,
    buffered: Float = 0f,
    showThumb: Boolean = true,
) {
    BoxWithConstraints(modifier.height(22.dp), contentAlignment = Alignment.CenterStart) {
        Box(
            Modifier
                .fillMaxWidth()
                .height(6.dp)
                .clip(CircleShape)
                .background(Color.White.copy(alpha = 0.24f)),
        ) {
            if (buffered > 0f) {
                Box(Modifier.fillMaxHeight().fillMaxWidth(buffered).background(Color.White.copy(alpha = 0.3f)))
            }
            Box(Modifier.fillMaxHeight().fillMaxWidth(fraction).background(accent, CircleShape))
        }
        if (showThumb) {
            val knob = if (focused) 22.dp else 16.dp
            Box(
                Modifier
                    .offset(x = (maxWidth * fraction - knob / 2).coerceIn(0.dp, (maxWidth - knob).coerceAtLeast(0.dp)))
                    .size(knob)
                    .background(Color.White, CircleShape),
            )
        }
    }
}
