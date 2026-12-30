/// The pieces a title page is made of (port of `ShowParts.swift`): header, rating line, Play button, Sub/Dub toggle,
/// description, genre chips.
library;

import 'package:yorin/design/widgets/glass.dart' show GlassBackdrop;
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/semantics.dart';

import '../../../design/theme.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/palette_extras.dart';
import '../media_widgets.dart';
import 'show_info.dart';
import '../../../l10n/l10n.dart';

IconData showFactIcon(ShowFactIcon icon) => switch (icon) {
      ShowFactIcon.calendar => CupertinoIcons.calendar,
      ShowFactIcon.hourglass => CupertinoIcons.hourglass,
      ShowFactIcon.sparkles => CupertinoIcons.sparkles,
      ShowFactIcon.checkmark => CupertinoIcons.checkmark_circle,
      ShowFactIcon.info => CupertinoIcons.info_circle,
      ShowFactIcon.paintbrush => CupertinoIcons.paintbrush,
      ShowFactIcon.seasons => CupertinoIcons.rectangle_stack,
      ShowFactIcon.antenna => CupertinoIcons.antenna_radiowaves_left_right,
      ShowFactIcon.clock => CupertinoIcons.clock,
      ShowFactIcon.season => CupertinoIcons.square_stack,
      ShowFactIcon.person => CupertinoIcons.person,
    };

class ShowHeader extends StatelessWidget {
  const ShowHeader({
    super.key,
    required this.title,
    required this.cover,
    this.kindLabel,
    this.facts = const [],
    this.rating,
    this.subtitle,
  });

  final String title;
  final String? cover;
  final String? kindLabel;
  final List<ShowFact> facts;
  final ({double value, String source})? rating;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Container(
              width: 118,
              decoration: const BoxDecoration(
                boxShadow: [BoxShadow(color: Color(0x40000000), blurRadius: 8, offset: Offset(0, 4))],
              ),
              child: MediaPoster(title: title, coverUrl: cover),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (kindLabel != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(kindLabel!,
                        style: IosType.caption.copyWith(
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1.2,
                            color: palette.readableAccent(palette.background))),
                  ),
                Semantics(
                  header: true,
                  child: Text(title,
                      maxLines: 4,
                      style: IosType.title3.copyWith(fontWeight: FontWeight.w700, color: palette.onSurface)),
                ),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(subtitle!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: IosType.subheadline.copyWith(color: palette.secondaryText)),
                  ),
                for (final fact in facts)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(width: 18, child: Icon(showFactIcon(fact.icon), size: 14, color: palette.secondaryText)),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(fact.text,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: IosType.subheadline.copyWith(color: palette.secondaryText)),
                        ),
                      ],
                    ),
                  ),
                if (rating != null)
                  Padding(padding: const EdgeInsets.only(top: 6), child: ShowRatingLine(value: rating!.value, source: rating!.source)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ShowRatingLine extends StatelessWidget {
  const ShowRatingLine({super.key, required this.value, required this.source});
  final double value;
  final String source;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      label: context.l10n.mediaRatedOn(value.toStringAsFixed(1), source),
      excludeSemantics: true,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        const Icon(CupertinoIcons.star_fill, size: 14, color: Color(0xFFFFCC00)),
        const SizedBox(width: 5),
        Text(value.toStringAsFixed(1),
            style: IosType.subheadline.semibold.copyWith(
                color: palette.onSurface, fontFeatures: const [ui.FontFeature.tabularFigures()])),
        const SizedBox(width: 5),
        Text(source, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
      ]),
    );
  }
}

/// A movie's tagline and rating capsules (`ShowMovieExtras`).
class ShowMovieExtras extends StatelessWidget {
  const ShowMovieExtras({super.key, this.tagline, required this.ratings});
  final String? tagline;
  final List<({double value, String source})> ratings;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (tagline != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          child: Text(tagline!,
              style: IosType.subheadline.copyWith(fontStyle: FontStyle.italic, color: palette.secondaryText)),
        ),
      if (ratings.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            for (final r in ratings)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: ShapeDecoration(shape: const StadiumBorder(), color: palette.onSurface.withValues(alpha: 0.07)),
                child: ShowRatingLine(value: r.value, source: r.source),
              ),
          ]),
        ),
    ]);
  }
}

/// The big Play button: the label, a progress hairline, long press to choose the source (`ShowPlayButton`).
class ShowPlayButton extends StatelessWidget {
  const ShowPlayButton({super.key, required this.title, required this.progress, required this.onPlay, required this.onChoose});
  final String title;
  final double progress;
  final VoidCallback onPlay;
  final VoidCallback onChoose;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: true,
      label: title,
      excludeSemantics: true,
      onTap: onPlay,
      customSemanticsActions: {CustomSemanticsAction(label: context.l10n.mediaChooseSource): onChoose},
      child: GestureDetector(
        onTap: onPlay,
        onLongPress: onChoose,
        child: Container(
          height: 54,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: palette.primary, borderRadius: BorderRadius.circular(14)),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(CupertinoIcons.play_fill, size: 18, color: palette.onPrimary),
                const SizedBox(width: 8),
                Text(title, style: IosType.headline.copyWith(color: palette.onPrimary)),
              ]),
              if (progress > 0)
                Positioned(
                  left: 10,
                  right: 10,
                  bottom: 4,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: progress.clamp(0, 1),
                      child: Container(height: 3, color: palette.onPrimary.withValues(alpha: 0.85)),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class ShowSubDubToggle extends StatelessWidget {
  const ShowSubDubToggle({super.key, required this.dub, required this.accent, required this.onAccent, required this.onChoose});
  final bool dub;
  final Color accent;
  final Color onAccent;
  final ValueChanged<bool> onChoose;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    Widget segment(bool isDub) {
      final selected = dub == isDub;
      return Semantics(
        selected: selected,
        button: true,
        label: isDub ? context.l10n.mediaDub : context.l10n.mediaSub,
        excludeSemantics: true,
        child: GestureDetector(
          onTap: () {
            if (!selected) onChoose(isDub);
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            decoration: ShapeDecoration(shape: const StadiumBorder(), color: selected ? accent : const Color(0x00000000)),
            child: Text(isDub ? context.l10n.mediaDub : context.l10n.mediaSub,
                style: IosType.subheadline.copyWith(fontWeight: FontWeight.w700, color: selected ? onAccent : palette.onSurface)),
          ),
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(30),
      child: GlassBackdrop(
        solid: palette.background,
        filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          padding: const EdgeInsets.all(3),
          decoration: ShapeDecoration(shape: const StadiumBorder(), color: palette.card(dark: context.isDark).withValues(alpha: 0.85)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [segment(false), const SizedBox(width: 2), segment(true)]),
        ),
      ),
    );
  }
}

/// The library / tracking / WebView row of a title: a glass bar of three actions (the screenshot's pill).
class ShowActionBar extends StatelessWidget {
  const ShowActionBar({super.key, required this.actions});
  final List<ShowAction> actions;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: palette.card(dark: context.isDark).withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: palette.onSurface.withValues(alpha: 0.08), width: 0.5),
      ),
      child: Row(children: [
        for (var i = 0; i < actions.length; i++) ...[
          if (i > 0) Container(width: 0.5, height: 26, color: palette.separator),
          Expanded(child: actions[i]),
        ],
      ]),
    );
  }
}

class ShowAction extends StatelessWidget {
  const ShowAction({super.key, required this.icon, required this.label, required this.onTap, this.active = false, this.tint});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool active;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = tint ?? palette.primary;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(width: 6),
            Flexible(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: IosType.body.copyWith(
                      fontWeight: FontWeight.w600, color: active ? palette.onSurface : palette.secondaryText)),
            ),
          ]),
        ),
      ),
    );
  }
}

class ShowDescription extends StatefulWidget {
  const ShowDescription({super.key, required this.text});
  final String text;

  @override
  State<ShowDescription> createState() => _ShowDescriptionState();
}

class _ShowDescriptionState extends State<ShowDescription> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          alignment: Alignment.topCenter,
          child: Text(widget.text,
              maxLines: _expanded ? null : 3,
              overflow: _expanded ? TextOverflow.visible : TextOverflow.ellipsis,
              style: IosType.subheadline.copyWith(color: palette.onSurface.withValues(alpha: 0.85))),
        ),
        const SizedBox(height: 4),
        GestureDetector(
          onTap: () => setState(() => _expanded = !_expanded),
          child: Text(_expanded ? context.l10n.mediaLess : context.l10n.mediaMoreText,
              style: IosType.subheadline.semibold.copyWith(color: palette.readableAccent(palette.background))),
        ),
      ]),
    );
  }
}

class ShowGenreChips extends StatelessWidget {
  const ShowGenreChips({super.key, required this.genres});
  final List<String> genres;

  @override
  Widget build(BuildContext context) {
    if (genres.isEmpty) return const SizedBox.shrink();
    final palette = context.palette;
    return SizedBox(
      height: 28,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: genres.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (_, i) => Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: ShapeDecoration(shape: const StadiumBorder(), color: palette.primary.withValues(alpha: 0.12)),
          child: Text(genres[i],
              style: IosType.caption.copyWith(fontWeight: FontWeight.w500, color: palette.readableAccent(palette.background))),
        ),
      ),
    );
  }
}

class ShowSectionTitle extends StatelessWidget {
  const ShowSectionTitle(this.title, {super.key});
  final String title;

  @override
  Widget build(BuildContext context) => Semantics(
        header: true,
        child: Text(title, style: IosType.subheadline.semibold.copyWith(color: context.palette.onSurface)),
      );
}

class ShowChip extends StatelessWidget {
  const ShowChip(this.title, {super.key, this.trailing, this.onTap});
  final String title;
  final IconData? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => SoftCapsule(label: title, trailing: trailing, onTap: onTap);
}

/// A full-width capsule button in the accent (iOS `ShowPrimaryCapsule`): body semibold, 44 points tall; unfilled it
/// is a faint grey capsule.
class ShowPrimaryCapsule extends StatelessWidget {
  const ShowPrimaryCapsule({super.key, required this.title, required this.icon, required this.onTap, this.filled = true});
  final String title;
  final IconData icon;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = filled ? palette.onPrimary : palette.onSurface;
    return Semantics(
      button: true,
      label: title,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 44,
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            shape: const StadiumBorder(),
            color: filled ? palette.primary : palette.onSurface.withValues(alpha: 0.07),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 17, color: color),
            const SizedBox(width: 6),
            Text(title, style: IosType.body.semibold.copyWith(color: color)),
          ]),
        ),
      ),
    );
  }
}
