/// Settings › Source health (iOS `SourceHealthView`): how each source the library uses has been doing, the last
/// success, what went wrong, and what to do about it (check again, or move its series to another source).
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/providers.dart';
import '../../data/db/repositories/manga_repository.dart' show LibraryManga;
import '../../data/settings/settings_providers.dart' show boolSettingProvider;
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../design/widgets/cover_image.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/large_title_page.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/states.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../sources/manga_source.dart';
import '../details/details_hooks.dart' show detailsPlatformProvider;
import '../settings/settings_format.dart' show relativeTime;
import '../settings/settings_keys.dart' show AppSettingKeys;
import '../settings/widgets/settings_group.dart';
import 'migration_screens.dart';
import 'source_health.dart';
import 'source_widgets.dart';
import '../../design/widgets/yorin_page_route.dart';
import '../../l10n/l10n.dart';

class SourceHealthScreen extends ConsumerWidget {
  const SourceHealthScreen({super.key});

  Color _tint(SourceHealthStatus status) => switch (status) {
        SourceHealthStatus.unknown => CupertinoColors.systemGrey,
        SourceHealthStatus.healthy => CupertinoColors.systemGreen,
        SourceHealthStatus.degraded => CupertinoColors.systemYellow,
        SourceHealthStatus.failing || SourceHealthStatus.dead => CupertinoColors.systemRed,
        SourceHealthStatus.needsCloudflare => CupertinoColors.systemOrange,
      };

  IconData _glyph(SourceHealthStatus status) => switch (status) {
        SourceHealthStatus.unknown => CupertinoIcons.question_circle,
        SourceHealthStatus.healthy => CupertinoIcons.checkmark_circle_fill,
        SourceHealthStatus.degraded => CupertinoIcons.exclamationmark_circle_fill,
        SourceHealthStatus.failing => CupertinoIcons.xmark_octagon_fill,
        SourceHealthStatus.needsCloudflare => CupertinoIcons.shield_lefthalf_fill,
        SourceHealthStatus.dead => CupertinoIcons.heart_slash_fill,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final health = ref.watch(sourceHealthProvider);
    final sources = {for (final s in ref.watch(sourcesProvider)) s.id: s};
    final library = ref.watch(libraryProvider).value ?? const <LibraryManga>[];
    // iOS leaves the local source out.
    final series = <int, List<LibraryManga>>{};
    for (final entry in library) {
      if (entry.manga.source == 0) continue;
      series.putIfAbsent(entry.manga.source, () => []).add(entry);
    }
    final ids = series.keys.toList()
      ..sort((a, b) {
        final left = health.status(a);
        final right = health.status(b);
        if (left != right) return right.severity.compareTo(left.severity);
        return (sources[a]?.name ?? '').toLowerCase().compareTo((sources[b]?.name ?? '').toLowerCase());
      });
    final notifier = ref.read(sourceHealthProvider.notifier);
    final icons = ref.watch(sourceIconsProvider);
    final platform = ref.read(detailsPlatformProvider);
    final checksOn = ref.watch(boolSettingProvider(AppSettingKeys.sourceHealthChecks));
    return InlineTitlePage(
      title: context.l10n.browseMenuSourceHealth,
      // iOS: `Button("Check all", systemImage: "arrow.clockwise")` in the toolbar, drawn as its icon.
      trailing: GlassIconButton(
        icon: CupertinoIcons.arrow_clockwise,
        semanticLabel: context.l10n.browseCheckAll,
        onPressed: health.checking.isNotEmpty ? null : () => notifier.checkAll([for (final id in ids) ?sources[id]]),
      ),
      child: SafeArea(
        bottom: false,
        child: ids.isEmpty
            ? Center(
                child: EmptyStateView(
                  icon: stethoscopeIcon,
                  title: context.l10n.browseNoSourcesInUse,
                  message: context.l10n.browseNoSourcesInUseMessage,
                ),
              )
            : ListView(
                padding: const EdgeInsets.only(bottom: Spacing.xxl).plusBottomInset(context),
                children: [
                  SettingsFirstSection(
                    child: SettingsGroup(
                      hasLeading: false,
                      footer: footerText(checksOn: checksOn, lastCheck: health.lastCheck),
                      children: [
                        for (final id in ids)
                          _HealthRow(
                            name: sources[id]?.name ?? context.l10n.browseSourceNumber('$id'),
                            lang: sources[id]?.lang,
                            icon: icons[id],
                            record: health.records[id],
                            status: health.status(id),
                            tint: _tint(health.status(id)),
                            glyph: _glyph(health.status(id)),
                            series: series[id] ?? const [],
                            installed: sources[id] != null,
                            checking: health.checking.contains(id),
                            onCheck: sources[id] == null ? null : () => notifier.check(sources[id]!),
                            // The user passes the check in the browser; it is never solved for them. Closing it checks
                            // the source again.
                            onWebView: switch (sourceWebsite(sources[id])) {
                              final site? when platform.canOpenWebView => () async {
                                  await platform.openWebView(
                                    context,
                                    site.replace(path: site.path.isEmpty ? '/' : site.path),
                                    title: sources[id]!.name,
                                  );
                                  final source = ref.read(sourcesProvider).where((s) => s.id == id).firstOrNull;
                                  if (source != null) await notifier.check(source);
                                },
                              _ => null,
                            },
                            onMigrate: () => Navigator.of(context).push(
                              YorinPageRoute<void>(builder: (_) => MigrationMangaScreen(sourceId: id)),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  /// iOS `SourceHealthView.footer`.
  static String footerText({required bool checksOn, DateTime? lastCheck, DateTime? now}) {
    final l10n = currentL10n();
    final checks = checksOn ? l10n.browseHealthChecksOn : l10n.browseHealthChecksOff;
    if (lastCheck == null) return checks;
    return '$checks ${l10n.browseLastCheck(relativeTime(lastCheck, now: now))}';
  }
}

class _HealthRow extends StatelessWidget {
  const _HealthRow({
    required this.name,
    required this.lang,
    required this.icon,
    required this.record,
    required this.status,
    required this.tint,
    required this.glyph,
    required this.series,
    required this.installed,
    required this.checking,
    required this.onCheck,
    required this.onWebView,
    required this.onMigrate,
  });

  final String name;
  final String? lang;
  final SourceIconData? icon;
  final SourceHealthRecord? record;
  final SourceHealthStatus status;
  final Color tint;
  final IconData glyph;

  /// The library series on this source, listed while it is struggling.
  final List<LibraryManga> series;
  final bool installed;
  final bool checking;
  final VoidCallback? onCheck;

  /// Null when the source has no site to open.
  final VoidCallback? onWebView;
  final VoidCallback onMigrate;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final secondary = IosType.caption.copyWith(color: settingsSecondaryLabel(context));
    final summary = SourceHealthLogic.errorSummary(record);
    final message = record?.lastFailure?.message;
    final last = record?.lastSuccess;
    final tint = CupertinoDynamicColor.resolve(this.tint, context);
    final dot = status.dot;
    return Padding(
      // A list row's insets plus `.padding(.vertical, 4)`.
      padding: const EdgeInsets.symmetric(horizontal: SettingsMetrics.inset, vertical: 15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SourceIconView(name: name, lang: lang, size: 36, data: icon),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: IosType.body.medium.copyWith(color: palette.onSurface)),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Icon(glyph, size: 12, color: tint),
                        const SizedBox(width: 4),
                        Text(status.title, style: IosType.caption.semibold.copyWith(color: tint)),
                      ],
                    ),
                  ],
                ),
              ),
              if (checking) const CupertinoActivityIndicator(),
            ],
          ),
          const SizedBox(height: 8),
          Text(context.l10n.browseLibrarySeries(series.length), style: secondary),
          const SizedBox(height: 2),
          Text(last == null ? context.l10n.browseNoSuccess : context.l10n.browseLastSuccess(relativeTime(last)), style: secondary),
          if (summary != null && status != SourceHealthStatus.healthy) ...[
            const SizedBox(height: 2),
            Text(summary, style: secondary),
            if (message != null) ...[
              const SizedBox(height: 2),
              Text(message, maxLines: 2, overflow: TextOverflow.ellipsis, style: secondary),
            ],
          ],
          if (!installed) ...[const SizedBox(height: 2), Text(context.l10n.browseExtensionNotInstalled, style: secondary)],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (installed)
                _BorderedButton(
                  label: context.l10n.browseCheckNow,
                  icon: CupertinoIcons.arrow_clockwise,
                  onTap: checking ? null : onCheck,
                ),
              if (onWebView != null)
                if (status == SourceHealthStatus.needsCloudflare)
                  _BorderedButton(
                    label: context.l10n.browseStatusNeedsCloudflare,
                    icon: CupertinoIcons.shield_lefthalf_fill,
                    tint: CupertinoColors.systemOrange.resolveFrom(context),
                    onTap: onWebView,
                  )
                else
                  _BorderedButton(label: context.l10n.browseWebView, icon: CupertinoIcons.compass, tint: palette.primary, onTap: onWebView),
              if (status != SourceHealthStatus.healthy && status != SourceHealthStatus.unknown)
                _BorderedButton(label: context.l10n.browseMigrateThese, icon: CupertinoIcons.arrow_right_arrow_left, onTap: onMigrate),
            ],
          ),
          if ((dot == SourceHealthDot.amber || dot == SourceHealthDot.red) && series.isNotEmpty)
            _AffectedSeries(series: series),
        ],
      ),
    );
  }
}

/// `.buttonStyle(.bordered).controlSize(.small)` with a `Label`: a capsule at 15% of the tint, caption semibold.
class _BorderedButton extends StatelessWidget {
  const _BorderedButton({required this.label, required this.icon, required this.onTap, this.tint});
  final String label;
  final IconData icon;
  final VoidCallback? onTap;

  /// The accent when null.
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = tint ?? palette.readableAccent(settingsCardColor(context));
    final enabled = onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Opacity(
          opacity: enabled ? 1 : 0.4,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: ShapeDecoration(color: color.withValues(alpha: 0.15), shape: const StadiumBorder()),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 12, color: color),
                const SizedBox(width: 4),
                Text(label, style: IosType.caption.semibold.copyWith(color: color)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// iOS `SourceHealthAffectedSeries`: a disclosure of the library series on a struggling source, each with "Find on
/// another source" (its title searched across the migration sources).
class _AffectedSeries extends ConsumerStatefulWidget {
  const _AffectedSeries({required this.series});
  final List<LibraryManga> series;

  @override
  ConsumerState<_AffectedSeries> createState() => _AffectedSeriesState();
}

class _AffectedSeriesState extends ConsumerState<_AffectedSeries> {
  var _expanded = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final accent = palette.readableAccent(settingsCardColor(context));
    final sorted = [...widget.series]..sort((a, b) => a.manga.title.toLowerCase().compareTo(b.manga.title.toLowerCase()));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _expanded = !_expanded),
          child: Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 2),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    context.l10n.browseAffectedSeries(widget.series.length),
                    style: IosType.caption.semibold.copyWith(color: palette.onSurface),
                  ),
                ),
                AnimatedRotation(
                  turns: _expanded ? 0.25 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: Icon(CupertinoIcons.chevron_right, size: 13, weight: 700, color: accent),
                ),
              ],
            ),
          ),
        ),
        if (_expanded)
          for (final item in sorted)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: 30,
                    height: 45,
                    child: CoverImage(url: item.manga.thumbnailUrl, radius: 4, framed: false),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      item.manga.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: IosType.footnote.copyWith(color: palette.onSurface),
                    ),
                  ),
                  Semantics(
                    button: true,
                    label: context.l10n.browseFindOnAnother,
                    excludeSemantics: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      // iOS `.migrateManga`: the saved migration sources are searched straight away.
                      onTap: () => pushMigration(context, ref, item.manga, quickStart: true),
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: ShapeDecoration(color: accent.withValues(alpha: 0.15), shape: const StadiumBorder()),
                        child: Icon(CupertinoIcons.search, size: 13, color: accent),
                      ),
                    ),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}
