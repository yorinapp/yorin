/// The one source row everywhere (Watching from, Where to watch, the player's rows and Playing from): the source's
/// icon, its name, then the kind badge (port of `SourceLabel`, `WatchSourceIcon`, `SourceKindCapsule` and
/// `PlayingFromLabel` in `App/Media/MediaSourceSwitcher.swift` and `WatchSourceIcon.swift`).
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../domain/media/watch_source.dart';
import '../../l10n/l10n.dart';
import 'ios_type.dart';
import 'source_image.dart';

/// The generic symbol shown when a source has no icon or it fails to load.
IconData watchSourceKindIcon(WatchSourceKind? kind) => switch (kind) {
      WatchSourceKind.aniyomi => CupertinoIcons.play_rectangle_fill,
      WatchSourceKind.cloudStream => CupertinoIcons.cloud_fill,
      WatchSourceKind.stremio => CupertinoIcons.square_stack_3d_up_fill,
      WatchSourceKind.extensionSource => CupertinoIcons.cube_box_fill,
      null => CupertinoIcons.play_circle_fill,
    };

/// A source's real icon at [size], the kind's generic symbol while it loads, when the source has none and when it
/// fails.
class WatchSourceIcon extends StatelessWidget {
  const WatchSourceIcon({super.key, this.kind, this.iconUrl, this.size = 20, this.onDark = false});

  final WatchSourceKind? kind;
  final String? iconUrl;
  final double size;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final secondary = CupertinoColors.secondaryLabel.resolveFrom(context);
    final fallback = Container(
      alignment: Alignment.center,
      color: onDark ? const Color(0x24FFFFFF) : CupertinoColors.label.resolveFrom(context).withValues(alpha: 0.08),
      child: Icon(
        watchSourceKindIcon(kind),
        size: size * 0.55,
        color: onDark ? const Color(0xD9FFFFFF) : secondary,
      ),
    );
    final url = WatchSourceInfo.icon([iconUrl]);
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.24),
        child: SizedBox.square(
          dimension: size,
          child: url == null
              ? fallback
              : Image(
                  image: sourceImageProvider(url, cacheWidth: decodeWidth(context, size)),
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => fallback,
                  frameBuilder: (context, child, frame, sync) => frame == null && !sync ? fallback : child,
                ),
        ),
      ),
    );
  }
}

/// The quiet kind badge beside a source's name ("CloudStream"): small, secondary, never truncates before the name.
class SourceKindCapsule extends StatelessWidget {
  const SourceKindCapsule({super.key, required this.kind, this.onDark = false});

  final WatchSourceKind kind;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final text = onDark ? const Color(0xB3FFFFFF) : CupertinoColors.secondaryLabel.resolveFrom(context);
    return ExcludeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: onDark ? const Color(0x24FFFFFF) : CupertinoColors.label.resolveFrom(context).withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(100),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          child: Text(
            kind.label,
            maxLines: 1,
            softWrap: false,
            style: IosType.caption2.semibold.copyWith(color: text),
          ),
        ),
      ),
    );
  }
}

/// Icon, name, then the kind capsule. The caller sets the text style ([DefaultTextStyle]).
class SourceLabel extends StatelessWidget {
  const SourceLabel({
    super.key,
    required this.name,
    this.kind,
    this.iconUrl,
    this.size = 22,
    this.onDark = false,
    this.spacing = 8,
    this.textStyle,
  });

  final String name;
  final WatchSourceKind? kind;
  final String? iconUrl;
  final double size;
  final bool onDark;
  final double spacing;
  final TextStyle? textStyle;

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      WatchSourceIcon(kind: kind, iconUrl: iconUrl, size: size, onDark: onDark),
      SizedBox(width: spacing),
      Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: textStyle)),
      if (kind != null) ...[
        SizedBox(width: spacing),
        SourceKindCapsule(kind: kind!, onDark: onDark),
      ],
    ]);
  }
}

/// "Playing from (icon) AnimeUnity CloudStream": the quiet line in the player (and under the spinner while the stream
/// opens).
class PlayingFromLabel extends StatelessWidget {
  const PlayingFromLabel({super.key, required this.source, this.capsule = false});

  final WatchSourceInfo source;
  final bool capsule;

  @override
  Widget build(BuildContext context) {
    final style = IosType.caption.copyWith(fontWeight: FontWeight.w500);
    final line = Row(mainAxisSize: MainAxisSize.min, children: [
      Text(context.l10n.mediaPlayingFrom, style: style.copyWith(color: const Color(0x99FFFFFF))),
      const SizedBox(width: 6),
      Flexible(
        child: SourceLabel(
          name: source.name,
          kind: source.kind,
          iconUrl: source.iconUrl,
          size: 20,
          onDark: true,
          spacing: 6,
          textStyle: style.copyWith(color: const Color(0xD9FFFFFF)),
        ),
      ),
    ]);
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: source.playingSpoken,
      identifier: 'player.playingFrom',
      child: capsule
          ? DecoratedBox(
              decoration: BoxDecoration(color: const Color(0x4D000000), borderRadius: BorderRadius.circular(100)),
              child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5), child: line),
            )
          : line,
    );
  }
}
