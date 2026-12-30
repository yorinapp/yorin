import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/theme.dart';
import '../../../design/widgets/palette_extras.dart';
import '../about_screen.dart' show linkOpenerProvider;
import '../widgets/settings_group.dart';
import '../widgets/settings_page.dart';
import 'contributors.dart';
import '../../../l10n/l10n.dart';

/// Settings › About › Contributors (iOS `ContributorsView`): Code, then Ideas and reports, and how to be listed.
class ContributorsScreen extends ConsumerStatefulWidget {
  const ContributorsScreen({super.key});

  @override
  ConsumerState<ContributorsScreen> createState() => _ContributorsScreenState();
}

class _ContributorsScreenState extends ConsumerState<ContributorsScreen> {
  @override
  void initState() {
    super.initState();
    // `.task { await store.refresh() }`.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(ref.read(contributorsProvider.notifier).refresh());
    });
  }

  @override
  Widget build(BuildContext context) {
    final groups = Contributors.group(ref.watch(contributorsProvider));
    return SettingsPage(
      title: context.l10n.settingsContributorsTitle,
      children: [
        // The people who make Yorin itself come first.
        SettingsGroup(header: context.l10n.settingsContributorsCore, children: const [CoreTeamRow()]),
        if (groups.code.isNotEmpty)
          SettingsGroup(
            header: context.l10n.settingsContributorsCode,
            children: [for (final person in groups.code) ContributorRow(person: person)],
          ),
        if (groups.ideas.isNotEmpty)
          SettingsGroup(
            header: context.l10n.settingsContributorsIdeas,
            children: [for (final person in groups.ideas) ContributorRow(person: person)],
          ),
        // `Section {} footer:`: a footer with no rows.
        Padding(
          padding: const EdgeInsets.only(top: SettingsMetrics.sectionGap - SettingsMetrics.footerTop),
          child: SettingsFooter(context.l10n.settingsContributorsFooter),
        ),
      ],
    );
  }
}

/// The people who make Yorin itself: the app's icon and a link to the source (iOS `CoreTeamRow`).
class CoreTeamRow extends ConsumerWidget implements SettingsRowLeading, SettingsSeparatorInset {
  const CoreTeamRow({super.key});

  static const url = 'https://github.com/yorinapp/yorin';

  @override
  bool get hasIcon => true;

  @override
  double get separatorInset => SettingsMetrics.inset + 40 + 12;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final base = CupertinoTheme.of(context).textTheme.textStyle;
    final footnote = base.copyWith(fontSize: 13, height: 18 / 13, letterSpacing: -0.08, color: settingsSecondaryLabel(context));
    final handleLine = 'yorinapp · ${ContributorPlatform.github.labelIn(context.l10n)}';
    return MergeSemantics(
      child: Semantics(
        link: true,
        child: SettingsRowBody(
          minHeight: SettingsMetrics.rowHeight,
          onTap: () => ref.read(linkOpenerProvider)(Uri.parse(url)),
          child: Row(
            children: [
              ExcludeSemantics(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(9),
                  child: Image.asset('assets/icons/YorinLogo.png', width: 40, height: 40, fit: BoxFit.cover),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      context.l10n.settingsContributorsCoreName,
                      style: base.copyWith(fontSize: 17, height: 22 / 17, letterSpacing: -0.43, color: context.palette.onSurface),
                    ),
                    const SizedBox(height: 2),
                    Text(handleLine, style: footnote),
                    const SizedBox(height: 2),
                    Text(context.l10n.settingsContributorsCoreText, style: footnote),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Icon(CupertinoIcons.arrow_up_right, size: 13, color: CupertinoColors.tertiaryLabel.resolveFrom(context)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One person: the 40-pt avatar, the name, "handle · Platform", each contribution, and ↗ when they have a link.
class ContributorRow extends ConsumerWidget implements SettingsRowLeading, SettingsSeparatorInset {
  const ContributorRow({super.key, required this.person});

  final Contributor person;

  @override
  bool get hasIcon => true;

  /// The List separator starts at the text: the 16-pt row inset, the 40-pt avatar and the 12-pt HStack spacing.
  @override
  double get separatorInset => SettingsMetrics.inset + 40 + 12;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final base = CupertinoTheme.of(context).textTheme.textStyle;
    final secondary = settingsSecondaryLabel(context);
    final footnote = base.copyWith(fontSize: 13, height: 18 / 13, letterSpacing: -0.08, color: secondary);
    final url = person.url;
    // One element to VoiceOver: the name, the handle and the contributions, and a link when there is one.
    return MergeSemantics(
      child: Semantics(
        link: url != null,
        child: SettingsRowBody(
          minHeight: SettingsMetrics.rowHeight,
          onTap: url == null ? null : () => ref.read(linkOpenerProvider)(url),
          child: Row(
            children: [
              ExcludeSemantics(child: ContributorAvatar(person: person)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      person.name,
                      style: base.copyWith(
                        fontSize: 17,
                        height: 22 / 17,
                        letterSpacing: -0.43,
                        color: palette.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text('${person.handle} · ${person.platform.labelIn(context.l10n)}', style: footnote),
                    for (final contribution in person.contributions) ...[
                      const SizedBox(height: 2),
                      Text(contribution.text, style: footnote),
                    ],
                  ],
                ),
              ),
              if (url != null)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Icon(
                    CupertinoIcons.arrow_up_right,
                    size: 13,
                    color: CupertinoColors.tertiaryLabel.resolveFrom(context),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The person's shared picture, loaded at runtime (never bundled); the initial on an accent circle while it loads
/// or when it fails.
class ContributorAvatar extends StatelessWidget {
  const ContributorAvatar({super.key, required this.person});

  final Contributor person;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final accent = palette.readableAccent(settingsCardColor(context));
    final initial = person.name.isEmpty ? '' : person.name.characters.first.toUpperCase();
    final fallback = Center(
      child: Text(
        initial,
        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: accent),
      ),
    );
    return ClipOval(
      child: SizedBox(
        width: 40,
        height: 40,
        child: DecoratedBox(
          decoration: BoxDecoration(color: palette.primary.withValues(alpha: 0.18)),
          child: Stack(
            fit: StackFit.expand,
            children: [
              fallback,
              if (person.avatar != null)
                Image.network(
                  person.avatar.toString(),
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  frameBuilder: (_, child, frame, sync) => frame == null && !sync ? const SizedBox.shrink() : child,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Suggested by `name`" for a feature's settings footer (iOS `FeatureCredit`), the name linked when the person has
/// a URL. Nothing when nobody is credited for [feature].
class FeatureCredit extends ConsumerStatefulWidget {
  const FeatureCredit({super.key, required this.feature, this.style});

  final String feature;
  final TextStyle? style;

  @override
  ConsumerState<FeatureCredit> createState() => _FeatureCreditState();
}

class _FeatureCreditState extends ConsumerState<FeatureCredit> {
  TapGestureRecognizer? _tap;

  @override
  void dispose() {
    _tap?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final person = Contributors.credit(widget.feature, ref.watch(contributorsProvider));
    if (person == null) return const SizedBox.shrink();
    final style = widget.style ?? settingsFooterStyle(context);
    final url = person.url;
    if (url == null) return Text(context.l10n.settingsContributorsSuggestedBy(person.name), style: style);
    // The name is a link inside the sentence: split the sentence around it.
    final parts = context.l10n.settingsContributorsSuggestedBy('\u0000').split('\u0000');
    _tap ??= TapGestureRecognizer();
    _tap!.onTap = () => ref.read(linkOpenerProvider)(url);
    final accent = context.palette.readableAccent(context.palette.background);
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          if (parts.first.isNotEmpty) TextSpan(text: parts.first),
          TextSpan(
            text: person.name,
            style: style.copyWith(color: accent),
            recognizer: _tap,
          ),
          if (parts.length > 1 && parts.last.isNotEmpty) TextSpan(text: parts.last),
        ],
      ),
    );
  }
}
