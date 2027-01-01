package mihon.feature.translation.manga

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import eu.kanade.presentation.player.readerGlass
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import yorin.core.translation.TranslationFailure

/**
 * The pill over the manga reader while pages translate ("Translating page 6…"), or the failure with Retry.
 * Hidden when idle. The On device model loads inside the first page, so the pill covers that wait too.
 */
@Composable
fun MangaTranslationPill(
    state: MangaTranslationState,
    onRetry: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val failed = state.failure != null
    val visible = state.enabled && (state.running || failed)
    // Keep the last content while fading out.
    val shown = remember { arrayOfNulls<MangaTranslationState>(1) }
    if (visible) shown[0] = state
    val s = shown[0] ?: return
    AnimatedVisibility(visible = visible, enter = fadeIn(), exit = fadeOut(), modifier = modifier) {
        val isFailed = s.failure != null
        Row(
            modifier = Modifier
                .readerGlass(RoundedCornerShape(50), tint = 0.55f)
                .padding(horizontal = 14.dp, vertical = 10.dp),
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (!isFailed) {
                CircularProgressIndicator(modifier = Modifier.size(16.dp), strokeWidth = 2.dp, color = Color.White)
                Text(
                    text = s.workingPage?.let { stringResource(MR.strings.translation_page_working, it) }
                        ?: stringResource(MR.strings.translation_working),
                    fontSize = 13.sp,
                    color = Color.White,
                )
            } else {
                Column {
                    if (s.upToPage > 0) {
                        Text(
                            stringResource(MR.strings.translation_up_to_page, s.upToPage),
                            fontSize = 13.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = Color.White,
                        )
                    }
                    Text(
                        text = failureText(s.failure, s.failureMessage),
                        fontSize = 12.sp,
                        color = Color.White.copy(alpha = 0.8f),
                        maxLines = 2,
                    )
                }
                Text(
                    text = stringResource(MR.strings.translation_retry),
                    fontSize = 13.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = Color.White,
                    modifier = Modifier.clickable(onClick = onRetry),
                )
            }
        }
    }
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
