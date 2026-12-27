package mihon.feature.tv

import androidx.compose.foundation.IndicationNodeFactory
import androidx.compose.foundation.LocalIndication
import androidx.compose.foundation.interaction.InteractionSource
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.ContentDrawScope
import androidx.compose.ui.node.DelegatableNode
import androidx.compose.ui.node.DrawModifierNode
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.LocalContentColor
import androidx.tv.material3.MaterialTheme
import mihon.feature.media.ui.MediaMode
import mihon.feature.media.ui.detail.ShowKind
import mihon.feature.media.ui.tint
import yorin.designsystem.theme.YorinFocusTokens

/** Sizes in dp on the 1120 × 630 dp reference screen set by prepareTvContext. */
object TvDimens {
    val PosterWidth = 150.dp
    val StillWidth = 232.dp
    val EpisodeWidth = 216.dp
    val CardGap = 24.dp
    val HeroHeight = 348.dp

    /** The widest a hero's or title page's text column gets, so it never runs under the artwork's subject. */
    val HeroTextWidth = 540.dp
    val TitleTextWidth = 600.dp
    val TitleLogoWidth = 460.dp
    val TitleLogoHeight = 130.dp

    /** Space above an empty page's hint. */
    val EmptyTop = 160.dp
    val EmptyTopInline = 48.dp
}

/** Moves focus to the TV shell's side menu, for pages whose own controls swallow Left (the hero carousel). */
val LocalTvToMenu = compositionLocalOf<(() -> Unit)?> { null }

/** Where content starts: the overscan margin, or just right of the side menu inside the TV shell. */
val LocalTvContentStart = compositionLocalOf<Dp> { YorinFocusTokens.SafeHorizontal }

private object TvNoOpIndication : IndicationNodeFactory {
    override fun create(
        interactionSource: InteractionSource,
    ): DelegatableNode = object : Modifier.Node(), DrawModifierNode {
        override fun ContentDrawScope.draw() {
            drawContent()
        }
    }

    override fun equals(other: Any?): Boolean = other === this

    override fun hashCode(): Int = 0
}

@Composable
fun TvTheme(content: @Composable () -> Unit) {
    // androidx.tv.material3 controls draw their own border, glow, scale, and focused fill; suppress generic ripple/ring.
    CompositionLocalProvider(
        LocalContentColor provides MaterialTheme.colorScheme.onSurface,
        LocalIndication provides TvNoOpIndication,
        content = content,
    )
}

val TvBackground: Color
    @Composable get() = MaterialTheme.colorScheme.background

/** The per-mode accents of the phone and desktop apps. */
object TvAccents {
    val Anime = ShowKind.ANIME.accent
    val Shows = ShowKind.TV.accent
    val Movies = ShowKind.MOVIE.accent
    val Manga = MediaMode.MANGA.tint
}

/** The tracked caps line above a hero title ("Continue watching"). */
val TvEyebrow = TextStyle(fontSize = 14.sp, fontWeight = FontWeight.Bold, letterSpacing = 1.6.sp)
