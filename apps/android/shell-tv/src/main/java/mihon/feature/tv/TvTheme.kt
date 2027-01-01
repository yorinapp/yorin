package mihon.feature.tv

import androidx.compose.foundation.IndicationNodeFactory
import androidx.compose.foundation.LocalIndication
import androidx.compose.foundation.interaction.InteractionSource
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.ContentDrawScope
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.node.DelegatableNode
import androidx.compose.ui.node.DrawModifierNode
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.LocalContentColor
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.darkColorScheme
import yorin.designsystem.theme.YorinFocusTokens

/** Sizes in dp on the 1280 × 720 dp reference TV viewport. */
object TvDimens {
    val PosterWidth = 148.dp
    val StillWidth = 236.dp
    val EpisodeWidth = 244.dp
    val CardGap = 20.dp
    val HeroHeight = 408.dp

    /** The widest a hero's or title page's text column gets, so it never runs under the artwork's subject. */
    val HeroTextWidth = 560.dp
    val TitleTextWidth = 620.dp
    val TitleLogoWidth = 460.dp
    val TitleLogoHeight = 130.dp

    val EmptyTop = 140.dp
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
fun TvTheme(
    accent: Color = LocalTvAccent.current,
    reduceMotion: Boolean = LocalTvReduceMotion.current,
    heroAutoRotate: Boolean = LocalTvHeroAutoRotate.current,
    content: @Composable () -> Unit,
) {
    val base = MaterialTheme.colorScheme
    val colors = remember(base, accent) {
        darkColorScheme(
            primary = accent,
            onPrimary = if (accent.luminance() > 0.55f) TvPalette.FocusDarkText else TvPalette.FocusWhite,
            primaryContainer = accent.copy(alpha = 0.24f),
            onPrimaryContainer = TvPalette.TextPrimary,
            secondary = TvModeAccents.Movies,
            onSecondary = TvPalette.FocusWhite,
            tertiary = TvModeAccents.Manga,
            onTertiary = TvPalette.FocusWhite,
            background = TvPalette.Ground,
            onBackground = TvPalette.TextPrimary,
            surface = TvPalette.Panel,
            onSurface = TvPalette.TextPrimary,
            surfaceVariant = TvPalette.CardSurface,
            onSurfaceVariant = TvPalette.TextSecondary,
            inverseSurface = TvPalette.FocusWhite,
            inverseOnSurface = TvPalette.FocusDarkText,
            error = TvPalette.Danger,
            onError = TvPalette.FocusDarkText,
            border = TvPalette.Divider,
            borderVariant = TvPalette.Divider,
            scrim = TvPalette.Scrim,
        )
    }
    MaterialTheme(colorScheme = colors) {
        // TV controls draw their own white outer gap-ring; suppress generic Compose ripple/focus indication.
        CompositionLocalProvider(
            LocalContentColor provides TvPalette.TextPrimary,
            LocalIndication provides TvNoOpIndication,
            LocalTvAccent provides accent,
            LocalTvReduceMotion provides reduceMotion,
            LocalTvHeroAutoRotate provides heroAutoRotate,
            content = content,
        )
    }
}

val TvBackground: Color
    @Composable get() = TvPalette.Ground

/** Mode accents matching Makogai's 10-foot TV palette. */
object TvAccents {
    val Anime = TvModeAccents.Anime
    val Shows = TvModeAccents.Movies
    val Movies = TvModeAccents.Movies
    val Manga = TvModeAccents.Manga
    val Books = TvModeAccents.Books
}

/** The tracked line above a hero title ("Continue · Anime"). */
val TvEyebrow = TextStyle(fontSize = 14.sp, fontWeight = FontWeight.Bold, letterSpacing = 0.6.sp)
