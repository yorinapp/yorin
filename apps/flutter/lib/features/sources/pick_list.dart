/// "Pick what to install", one row per source whatever its languages (iOS `SourcesRepoPicker.swift`, board
/// "Sources cleanup"): the rows, the whole list on its own page, the language chips and the loading, error and
/// already-added states around them.
library;

import 'dart:ui' show ImageFilter;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yorin/design/widgets/glass.dart' show GlassBackdrop;

import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../domain/sources/source_language_groups.dart';
import '../../domain/sources/source_rows.dart';
import '../../l10n/l10n.dart';
import '../../sources/mihon/mihon_models.dart';
import '../browse/browse_prefs.dart';
import '../browse/source_sections.dart' show languageName;
import 'install_queue.dart';
import 'source_widgets.dart';
import 'sources_catalog.dart';
import 'sources_logic.dart';

/// Every language a repository's entry serves; none for a provider plugin.
List<String> spokenLanguages(CatalogEntry entry) {
  if (entry.runtime == CatalogRuntime.provider) return const [];
  final all = [
    ...?entry.mihon?.sources.map((MihonAvailableSource s) => s.lang),
    ...?entry.js?.sources.map((s) => s.lang),
    ...?entry.aix?.info.languages,
  ];
  final seen = <String>{};
  final found = [for (final l in all) if (l.isNotEmpty && seen.add(l)) l];
  return found.isEmpty ? [entry.lang] : found;
}

/// A catalog entry as the pick list reads it.
SourcePick pickOf(CatalogEntry entry) => SourcePick(
      id: entry.id,
      name: entry.name,
      lang: entry.lang,
      languages: spokenLanguages(entry),
      repository: SourcesLogic.repositoryKey(entry.repository),
      package: entry.mihon == null ? null : entry.pkg,
      popular: entry.popular,
      runnable: entry.runnable,
      installed: entry.installed,
    );

/// Names up to [named] languages, else "12 languages".
String pickLanguageText(BuildContext context, List<String> codes, {int named = SourceLanguageGroups.namedLanguages}) =>
    codes.length > named ? context.l10n.browseLanguagesCount(codes.length) : codes.map(languageName).join(', ');

/// What a pick list does with its rows.
class SourcePickActions {
  const SourcePickActions({required this.toggle, required this.get, required this.entries, this.added = false});

  /// The repository is added already: rows say Installed or offer Get.
  final bool added;
  final void Function(SourcePickGroup) toggle;
  final void Function(SourcePickGroup) get;

  /// The catalog entries behind the picks, by id.
  final Map<String, CatalogEntry> entries;
}

/// One row: checkbox (or Installed and Get once the repo is added), icon or letter tile, name, badges and detail.
class SourcePickRow extends ConsumerWidget {
  const SourcePickRow({super.key, required this.group, required this.ticked, required this.actions});
  final SourcePickGroup group;
  final bool ticked;
  final SourcePickActions actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final queue = ref.watch(installQueueProvider);
    final entries = [for (final p in group.picks) ?actions.entries[p.id]];
    final first = entries.firstOrNull;
    final states = [for (final p in group.picks) queue.stateOf(p.id)];
    final state = states.where((s) => s.isActive).firstOrNull ?? states.whereType<InstallDone>().firstOrNull ?? queue.stateOf(group.picks.first.id);
    final installed = group.installed || state is InstallDone;
    final icon = entries.map((e) => e.iconUrl).whereType<String>().firstOrNull;
    final version = first?.detail.split(' · ').where((p) => p.startsWith('v')).lastOrNull;
    final detail = !group.runnable
        ? context.l10n.browseDoesntRunHere
        : [
            if (first?.runtime == CatalogRuntime.provider) first!.detail,
            pickLanguageText(context, group.languages),
            if (first?.runtime != CatalogRuntime.provider) ?version,
            if (!actions.added && installed) context.l10n.browseInstalled,
          ].where((p) => p.isNotEmpty).join(' · ');
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Row(
          children: [
            if (!actions.added) ...[
              SizedBox(
                width: 24,
                height: 24,
                child: installed
                    ? const Icon(CupertinoIcons.checkmark_circle_fill, size: 22, color: CupertinoColors.systemGreen)
                    : state.isActive
                        ? const CupertinoActivityIndicator(radius: 8)
                        : Opacity(opacity: group.runnable ? 1 : 0.3, child: SourceCheckbox(on: ticked)),
              ),
              const SizedBox(width: 12),
            ],
            SourceIconView(name: group.name, size: 36, url: icon),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(group.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                      ),
                      if (group.popular) ...[const SizedBox(width: 6), SourceBadge(context.l10n.browseBadgePopular)],
                      if (first?.nsfw ?? false) ...[const SizedBox(width: 6), const SourceBadge('18+')],
                      if (first?.unverified ?? false) ...[const SizedBox(width: 6), SourceBadge(context.l10n.browseBadgeUnverified)],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    detail,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: IosType.caption.copyWith(color: group.runnable ? secondaryLabel(context) : CupertinoColors.systemOrange),
                  ),
                ],
              ),
            ),
            if (actions.added) ...[
              const SizedBox(width: 8),
              if (installed)
                Text(context.l10n.browseInstalled, style: IosType.caption.semibold.copyWith(color: secondaryLabel(context)))
              else if (group.runnable)
                SourceGetControl(state: state, onPressed: () => actions.get(group)),
            ],
          ],
        ),
      ),
    );
    if (actions.added) return content;
    return Semantics(
      button: true,
      selected: ticked,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: group.ids.isEmpty || state.isActive ? null : () => actions.toggle(group),
        child: content,
      ),
    );
  }
}

/// A card of pick rows, with an optional [footer].
class SourcePickCard extends StatelessWidget {
  const SourcePickCard({super.key, required this.groups, required this.ticked, required this.actions, this.footer = const []});
  final List<SourcePickGroup> groups;
  final Set<String> ticked;
  final SourcePickActions actions;
  final List<Widget> footer;

  @override
  Widget build(BuildContext context) {
    final divider = Padding(padding: const EdgeInsets.only(left: 14), child: Container(height: 1 / 3, color: context.palette.separator));
    final rows = [
      for (final group in groups) SourcePickRow(key: ValueKey(group.id), group: group, ticked: group.isTicked(ticked), actions: actions),
      ...footer,
    ];
    return SourcesCard(
      dividers: false,
      children: [
        for (var i = 0; i < rows.length; i++) ...[if (i > 0) divider, rows[i]],
      ],
    );
  }
}

/// "English 6", "Japanese 3", "+ 29 languages": yours, then how many more the repository has.
class SourceLanguageChips extends ConsumerWidget {
  const SourceLanguageChips({super.key, required this.list});
  final SourcePickList list;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final mine = [
      for (final c in ref.watch(languageOrderProvider))
        if (SourceLanguageGroups.code(c) != 'all' && list.count(c) > 0) c,
    ];
    final more = list.languageCount > mine.length ? list.languageCount - mine.length : 0;
    Widget chip(String title, {required bool on}) => Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: ShapeDecoration(color: on ? palette.onSurface : palette.onSurface.withValues(alpha: 0.08), shape: const StadiumBorder()),
          child: Center(
            widthFactor: 1,
            child: Text(
              title,
              maxLines: 1,
              style: IosType.footnote.copyWith(fontWeight: on ? FontWeight.w600 : FontWeight.w500, color: on ? palette.background : palette.onSurface),
            ),
          ),
        );
    if (mine.isEmpty && more == 0) return const SizedBox.shrink();
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final c in mine) chip(context.l10n.browseLanguageChipCount(languageName(c), list.count(c)), on: true),
        if (more > 0) chip(context.l10n.browseMoreLanguages(more), on: false),
      ],
    );
  }
}

/// The search field of a pick list.
class SourcePickSearchField extends StatelessWidget {
  const SourcePickSearchField({super.key, required this.controller, required this.count, required this.onChanged});
  final TextEditingController controller;
  final int count;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final secondary = secondaryLabel(context);
    return Container(
      height: 42,
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: ShapeDecoration(color: palette.onSurface.withValues(alpha: 0.08), shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(12))),
      child: Row(
        children: [
          Icon(CupertinoIcons.search, size: 17, color: secondary),
          const SizedBox(width: 8),
          Expanded(
            child: CupertinoTextField(
              controller: controller,
              placeholder: context.l10n.browseSearchSourcesCount(count),
              placeholderStyle: IosType.body.copyWith(color: tertiaryLabel(context)),
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: TextInputAction.search,
              decoration: null,
              padding: EdgeInsets.zero,
              style: IosType.body.copyWith(color: palette.onSurface),
              onChanged: onChanged,
            ),
          ),
          if (controller.text.isNotEmpty)
            Semantics(
              button: true,
              label: context.l10n.browseClearSearch,
              child: GestureDetector(
                onTap: () {
                  controller.clear();
                  onChanged('');
                },
                child: Icon(CupertinoIcons.xmark_circle_fill, size: 17, color: secondary),
              ),
            ),
        ],
      ),
    );
  }
}

/// The whole list, with search: your languages first, the others folded under them.
class SourcePickPage extends ConsumerStatefulWidget {
  const SourcePickPage({super.key, required this.title, required this.list, required this.ticked, required this.actions});
  final String title;
  final SourcePickList list;
  final ValueNotifier<Set<String>> ticked;
  final SourcePickActions actions;

  @override
  ConsumerState<SourcePickPage> createState() => _SourcePickPageState();
}

class _SourcePickPageState extends ConsumerState<SourcePickPage> {
  final _search = TextEditingController();
  var _showsOthers = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final text = _search.text.trim().toLowerCase();
    List<SourcePickGroup> matching(List<SourcePickGroup> groups) =>
        text.isEmpty ? groups : [for (final g in groups) if (g.name.toLowerCase().contains(text)) g];
    final shown = matching(widget.list.shown);
    final others = matching(widget.list.others);
    final open = _showsOthers || text.isNotEmpty;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(middle: Text(widget.title), backgroundColor: palette.background.withValues(alpha: 0.92), border: null),
      child: SafeArea(
        bottom: false,
        child: ValueListenableBuilder(
          valueListenable: widget.ticked,
          builder: (context, ticked, _) => ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.only(top: 8, bottom: MediaQuery.paddingOf(context).bottom + 24),
            children: [
              SourcePickSearchField(controller: _search, count: widget.list.entries, onChanged: (_) => setState(() {})),
              if (shown.isNotEmpty) ...[
                SourcesSectionLabel(context.l10n.browseInYourLanguages(shown.length)),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: SourcePickCard(groups: shown, ticked: ticked, actions: widget.actions)),
              ],
              if (others.isNotEmpty) ...[
                SourcesSectionLabel(
                  context.l10n.browseOtherLanguages(others.length),
                  trailing: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: text.isNotEmpty ? null : () => setState(() => _showsOthers = !_showsOthers),
                    child: Text(
                      open ? context.l10n.browseHide : context.l10n.browseShow,
                      style: IosType.footnote.semibold.copyWith(color: palette.readableAccent(palette.background)),
                    ),
                  ),
                ),
                if (open)
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: SourcePickCard(groups: others, ticked: ticked, actions: widget.actions)),
              ],
              if (shown.isEmpty && others.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(context.l10n.browseNothingMatches(_search.text), style: IosType.subheadline.copyWith(color: secondaryLabel(context))),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// MARK: States

/// Loading: the card and five rows as grey shapes, "Reading the repo…" between them.
class SourcePickSkeleton extends StatelessWidget {
  const SourcePickSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    Widget block(double width, double height, double radius) => Container(
          width: width,
          height: height,
          decoration: ShapeDecoration(
            color: palette.onSurface.withValues(alpha: 0.08),
            shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(radius)),
          ),
        );
    Widget lines(List<Widget> children) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);
    final divider = Padding(padding: const EdgeInsets.only(left: 14), child: Container(height: 1 / 3, color: palette.separator));
    return Semantics(
      label: context.l10n.browseReadingRepo,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SourcesCard(
              padding: const EdgeInsets.all(14),
              child: Row(children: [block(46, 46, 12), const SizedBox(width: 12), lines([block(170, 14, 7), const SizedBox(height: 7), block(230, 10, 5)])]),
            ),
            const SizedBox(height: 12),
            Text(context.l10n.browseReadingRepo, style: IosType.footnote.copyWith(color: secondaryLabel(context))),
            const SizedBox(height: 12),
            SourcesCard(
              dividers: false,
              children: [
                for (var i = 0; i < 5; i++) ...[
                  if (i > 0) divider,
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: Row(
                      children: [
                        block(24, 24, 12),
                        const SizedBox(width: 12),
                        block(36, 36, 10),
                        const SizedBox(width: 12),
                        lines([block(const <double>[190, 150, 220, 170, 140][i], 12, 6), const SizedBox(height: 6), block(const <double>[120, 80, 150, 100, 70][i], 10, 5)]),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// "Couldn't read this repo", why, Try again and Edit link.
class SourcePickError extends StatelessWidget {
  const SourcePickError({super.key, required this.message, required this.retry, required this.edit});
  final String message;
  final VoidCallback retry;
  final VoidCallback edit;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    Widget capsule(String title, VoidCallback onTap, {required Color fill, required TextStyle style, double inset = 14}) => Semantics(
          button: true,
          child: GestureDetector(
            onTap: onTap,
            child: Container(
              height: 40,
              padding: EdgeInsets.symmetric(horizontal: inset),
              decoration: ShapeDecoration(color: fill, shape: const StadiumBorder()),
              child: Center(widthFactor: 1, child: Text(title, style: style)),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: SourcesCard(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(CupertinoIcons.exclamationmark_circle, size: 24, color: CupertinoColors.systemRed),
            const SizedBox(height: 10),
            Text(context.l10n.browseCouldntReadTitle, style: IosType.headline.copyWith(color: palette.onSurface)),
            const SizedBox(height: 10),
            Text(message, style: IosType.subheadline.copyWith(color: secondaryLabel(context))),
            const SizedBox(height: 16),
            Row(
              children: [
                capsule(context.l10n.browseTryAgain, retry, fill: palette.primary, style: IosType.subheadline.bold.copyWith(color: palette.onPrimary), inset: 18),
                const SizedBox(width: 8),
                capsule(context.l10n.browseEditLink, edit,
                    fill: palette.onSurface.withValues(alpha: 0.08), style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// "Already added · 2 installed. Pick more below."
class SourcePickAddedBanner extends StatelessWidget {
  const SourcePickAddedBanner({super.key, required this.installed});
  final int installed;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: ShapeDecoration(
          color: CupertinoColors.systemGreen.withValues(alpha: 0.14),
          shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14)),
        ),
        child: Text(
          installed > 0 ? context.l10n.browseAlreadyAddedInstalled(installed) : context.l10n.browseAlreadyAddedPick,
          style: IosType.subheadline.semibold.copyWith(color: CupertinoColors.systemGreen),
        ),
      );
}

/// iOS `.background(.bar)` under a sheet's or page's bottom buttons: the bar material, blurred.
class SourcesBottomBar extends StatelessWidget {
  const SourcesBottomBar({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ClipRect(
      child: GlassBackdrop(
        solid: palette.background,
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          decoration: BoxDecoration(
            color: (context.isDark ? const Color(0xFF1C1C1E) : const Color(0xFFF9F9F9)).withValues(alpha: 0.8),
            border: Border(top: BorderSide(color: palette.separator, width: 1 / 3)),
          ),
          padding: EdgeInsets.fromLTRB(16, 10, 16, 10 + MediaQuery.paddingOf(context).bottom),
          child: child,
        ),
      ),
    );
  }
}
