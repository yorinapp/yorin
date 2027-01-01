/// What the TV pages show: one title card and one titled row of them (Android `TvItem` and `TvRowData`).
library;

import 'dart:ui';

/// One card: a poster or a 16:9 still, the text under it, what OK does and what the hero shows for it.
class TvItem {
  const TvItem({
    required this.key,
    required this.title,
    this.image,
    this.backdrop,
    this.meta,
    this.description,
    this.progress,
    this.accent,
    this.eyebrow,
    this.badge,
    this.onSelect,
    this.onLongSelect,
    this.onPlay,
  });

  /// Stable across rebuilds ("media:12", "anilist:5"): focus returns to the card with this key.
  final String key;
  final String title;
  final String? image;
  final String? backdrop;

  /// "2021 · Movie · ★ 8.1".
  final String? meta;
  final String? description;

  /// 0..1 while the title is started and not finished.
  final double? progress;

  /// The focus ring and progress colour; the section's accent when null.
  final Color? accent;

  /// The hero's small label above the title ("Continue watching").
  final String? eyebrow;
  final String? badge;
  final VoidCallback? onSelect;

  /// Held OK, or the menu key: Continue watching offers its page and removing the card.
  final VoidCallback? onLongSelect;

  /// The hero's Play button; none when there is nothing to play yet.
  final VoidCallback? onPlay;
}

/// A titled row. [loading] shows grey placeholder cards in place of [items].
class TvRowData {
  const TvRowData({
    required this.key,
    required this.title,
    required this.items,
    this.subtitle,
    this.wide = false,
    this.loading = false,
    this.initialIndex = 0,
    this.onSeeAll,
  });

  final String key;
  final String title;
  final List<TvItem> items;
  final String? subtitle;

  /// 16:9 stills (Continue watching) instead of 2:3 posters.
  final bool wide;
  final bool loading;

  /// The card the row starts scrolled to (the episode to resume).
  final int initialIndex;

  /// A "See all" tile ends the row.
  final VoidCallback? onSeeAll;

  bool get visible => loading || items.isNotEmpty;
}
