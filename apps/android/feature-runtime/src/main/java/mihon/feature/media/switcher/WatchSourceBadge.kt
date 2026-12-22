package mihon.feature.media.switcher

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import coil3.SingletonImageLoader
import coil3.compose.AsyncImage
import coil3.request.ImageRequest
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Movie
import mihon.icons.materialsymbols.rounded.Public
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource

@Composable
fun WatchSourceKind.label(): String = stringResource(
    when (this) {
        WatchSourceKind.ANIYOMI -> MR.strings.media_source_kind_aniyomi
        WatchSourceKind.CLOUDSTREAM -> MR.strings.media_source_kind_cloudstream
        WatchSourceKind.STREMIO -> MR.strings.media_source_kind_stremio
        WatchSourceKind.EXTENSION -> MR.strings.media_source_kind_extension
    },
)

/** The quiet kind badge beside a source's name ("CloudStream"): small, secondary, faint fill. */
@Composable
fun SourceKindCapsule(kind: WatchSourceKind, modifier: Modifier = Modifier, color: Color? = null) {
    val text = color ?: MaterialTheme.colorScheme.onSurfaceVariant
    Text(
        kind.label(),
        style = MaterialTheme.typography.labelSmall,
        color = text,
        maxLines = 1,
        softWrap = false,
        modifier = modifier
            .clip(CircleShape)
            .background(text.copy(alpha = 0.12f))
            .padding(horizontal = 7.dp, vertical = 2.dp),
    )
}

/** A source's real icon (add-on logo, extension icon), or a generic kind icon when it has none or fails to load. */
@Composable
fun SourceIcon(icon: String?, kind: WatchSourceKind?, modifier: Modifier = Modifier, size: Dp = 20.dp) {
    val shape = RoundedCornerShape(5.dp)
    val model = WatchSourceKind.iconModel(icon)
    Box(modifier.size(size).clip(shape), contentAlignment = Alignment.Center) {
        val fallback = @Composable {
            Icon(
                if (kind == WatchSourceKind.STREMIO) MaterialSymbols.Rounded.Movie else MaterialSymbols.Rounded.Public,
                contentDescription = null,
                tint = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.size(size * 0.8f),
            )
        }
        if (model == null) {
            fallback()
        } else {
            AsyncImage(model = model, contentDescription = null, modifier = Modifier.size(size))
        }
    }
}

/** Loads every choice's icon into Coil's cache once the title has its choices, so menus show them at once. */
@Composable
fun PrefetchSourceIcons(choices: List<WatchChoice>) {
    val context = LocalContext.current
    LaunchedEffect(choices) {
        val loader = SingletonImageLoader.get(context)
        choices.mapNotNull { WatchSourceKind.iconModel(it.icon) }.distinct().forEach {
            loader.enqueue(ImageRequest.Builder(context).data(it).build())
        }
    }
}

/**
 * The one way a source is shown everywhere (Watching from chip and menu, stream picker, player): its icon, name
 * ([text] when the line says more than the name) and kind capsule, spoken as "name, kind". A null [kind] shows no capsule.
 */
@Composable
fun SourceLabel(
    name: String,
    kind: WatchSourceKind?,
    icon: String?,
    modifier: Modifier = Modifier,
    text: String = name,
    textStyle: TextStyle = MaterialTheme.typography.labelLarge,
    color: Color = Color.Unspecified,
    capsuleColor: Color? = null,
    iconSize: Dp = 20.dp,
    fontWeight: FontWeight? = null,
) {
    val spoken = WatchSourceKind.spoken(name, kind?.label())
    Row(
        modifier.clearAndSetSemantics { contentDescription = spoken },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        SourceIcon(icon, kind, size = iconSize)
        Spacer(Modifier.width(8.dp))
        Text(
            text,
            style = textStyle,
            color = color,
            fontWeight = fontWeight,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f, fill = false),
        )
        if (kind != null) {
            Spacer(Modifier.width(8.dp))
            SourceKindCapsule(kind, color = capsuleColor)
        }
    }
}

/** "Playing from <icon> AnimeUnity <kind>", read as "Playing from AnimeUnity, CloudStream". */
@Composable
fun PlayingFromLine(
    name: String,
    kind: WatchSourceKind?,
    icon: String?,
    color: Color,
    fontSize: TextUnit,
    modifier: Modifier = Modifier,
) {
    val spoken = stringResource(MR.strings.media_playing_from, WatchSourceKind.spoken(name, kind?.label()))
    Row(
        modifier.clearAndSetSemantics { contentDescription = spoken },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            stringResource(MR.strings.media_playing_from_label),
            color = color.copy(alpha = 0.7f),
            fontSize = fontSize,
            maxLines = 1,
        )
        Spacer(Modifier.width(8.dp))
        SourceLabel(
            name,
            kind,
            icon,
            textStyle = TextStyle(fontSize = fontSize),
            color = color,
            capsuleColor = color.copy(alpha = 0.7f),
            fontWeight = FontWeight.SemiBold,
        )
    }
}
