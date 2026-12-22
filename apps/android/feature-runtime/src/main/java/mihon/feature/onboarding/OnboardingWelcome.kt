package mihon.feature.onboarding

import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import mihon.feature.brand.YorinIcon
import mihon.feature.brand.YorinWordmark
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Book
import mihon.icons.materialsymbols.rounded.CollectionsBookmark
import mihon.icons.materialsymbols.rounded.Explore
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.IosColors
import tachiyomi.presentation.core.theme.SettingsIcon

/** The first step: the app icon over a fan of covers, its name and tagline, and what it does. */
@Composable
internal fun WelcomeStep(isCurrent: Boolean) {
    var appeared by remember { mutableStateOf(false) }
    LaunchedEffect(isCurrent) { if (isCurrent) appeared = true }
    val reveal by animateFloatAsState(
        targetValue = if (appeared) 1f else 0f,
        animationSpec = spring(dampingRatio = 0.6f, stiffness = Spring.StiffnessLow),
        label = "welcomeReveal",
    )
    val features = listOf(
        Triple(
            MaterialSymbols.Rounded.Explore,
            IosColors.Blue,
            MR.strings.onboarding_feature_sources_title to MR.strings.onboarding_feature_sources_detail,
        ),
        Triple(
            MaterialSymbols.Rounded.CollectionsBookmark,
            IosColors.Red,
            MR.strings.onboarding_feature_library_title to MR.strings.onboarding_feature_library_detail,
        ),
        Triple(
            MaterialSymbols.Rounded.Book,
            IosColors.Green,
            MR.strings.onboarding_feature_reader_title to MR.strings.onboarding_feature_reader_detail,
        ),
    )
    Column(
        modifier = Modifier.fillMaxWidth(),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(30.dp),
    ) {
        WelcomeArt(reveal = reveal, drifting = isCurrent && appeared)
        Column(
            modifier = Modifier.alpha(reveal.coerceIn(0f, 1f)),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Text(
                text = stringResource(MR.strings.onboarding_welcome_to),
                style = MaterialTheme.typography.titleLarge,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            YorinWordmark(color = MaterialTheme.colorScheme.onSurface, modifier = Modifier.height(44.dp))
            Text(
                text = stringResource(MR.strings.yorin_tagline),
                style = MaterialTheme.typography.titleMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                textAlign = TextAlign.Center,
            )
        }
        Column(
            modifier = Modifier.fillMaxWidth().padding(horizontal = 4.dp),
            verticalArrangement = Arrangement.spacedBy(18.dp),
        ) {
            features.forEachIndexed { index, (icon, color, text) ->
                Row(
                    modifier = Modifier
                        .alpha(((reveal - index * 0.12f) / 0.6f).coerceIn(0f, 1f))
                        .offset(y = (18 * (1f - reveal).coerceIn(0f, 1f)).dp),
                    horizontalArrangement = Arrangement.spacedBy(14.dp),
                ) {
                    SettingsIcon(icon = icon, color = color, size = 36.dp)
                    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text(stringResource(text.first), style = MaterialTheme.typography.titleMedium)
                        Text(
                            text = stringResource(text.second),
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
            }
        }
    }
}

/** Where each cover ends up: its tilt in degrees and its offset in dp. */
private class Slot(val angle: Float, val x: Float, val y: Float)

private val fan = listOf(Slot(-18f, -96f, 14f), Slot(-7f, -48f, -10f), Slot(7f, 48f, -10f), Slot(18f, 96f, 14f))

/** The app icon in front of four covers that fan out and drift gently while the step is on screen. */
@Composable
private fun WelcomeArt(reveal: Float, drifting: Boolean) {
    val float by rememberInfiniteTransition(label = "welcomeDrift").animateFloat(
        initialValue = -1f,
        targetValue = 1f,
        animationSpec = infiniteRepeatable(tween(2600, easing = FastOutSlowInEasing), RepeatMode.Reverse),
        label = "drift",
    )
    Box(
        modifier = Modifier.fillMaxWidth().height(180.dp).padding(top = 12.dp),
        contentAlignment = Alignment.Center,
    ) {
        fan.forEachIndexed { index, slot ->
            val bob = if (drifting) float * 5f * (if (index % 2 == 0) 1 else -1) else 0f
            CoverSketch(
                seed = index,
                modifier = Modifier
                    .size(width = 80.dp, height = 118.dp)
                    .offset(x = (slot.x * reveal).dp, y = (slot.y * reveal + bob).dp)
                    .rotate(slot.angle * reveal)
                    .alpha(reveal.coerceIn(0f, 1f)),
            )
        }
        YorinIcon(
            Modifier
                .size(112.dp)
                .scale((0.6f + 0.4f * reveal).coerceAtLeast(0.6f))
                .alpha(reveal.coerceIn(0f, 1f))
                .shadow(18.dp, RoundedCornerShape(25.dp)),
        )
    }
}

/** A made-up cover in the theme's colours: a gradient with a title block and a few lines. */
@Composable
private fun CoverSketch(seed: Int, modifier: Modifier = Modifier) {
    val primary = MaterialTheme.colorScheme.primary
    val secondary = MaterialTheme.colorScheme.secondary
    val tones = listOf(primary, secondary, primary.copy(alpha = 0.75f), secondary)
    val shape = RoundedCornerShape(10.dp)
    Box(
        modifier = modifier
            .shadow(8.dp, shape)
            .clip(shape)
            .background(
                Brush.linearGradient(listOf(tones[seed % 4], tones[(seed + 1) % 4].copy(alpha = 0.85f))),
            ),
    ) {
        Column(
            modifier = Modifier.align(Alignment.BottomStart).padding(9.dp),
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            Box(Modifier.size(34.dp, 5.dp).background(Color.White.copy(alpha = 0.85f), RoundedCornerShape(50)))
            Box(Modifier.size(24.dp, 4.dp).background(Color.White.copy(alpha = 0.5f), RoundedCornerShape(50)))
        }
    }
}
