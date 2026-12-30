/// What the update from the native app could not bring over, kept until the user has fixed it: the row in Settings,
/// the "Finish the update" page and the buttons that lead to each fix. Boards: docs/design/finish-the-update.
library;

import 'dart:async';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../data/importer/android_import_bootstrap.dart' show createAndroidImporter;
import '../../data/importer/migration_issue.dart';
import '../../data/settings/settings_providers.dart';
import '../../data/tracking/tracker_id.dart';
import '../../data/tracking/tracking_manager.dart';
import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/yorin_alert.dart';
import '../../l10n/l10n.dart';
import '../details/details_database.dart' show appDatabaseProvider;
import '../novels/books/book_servers.dart';
import '../servers/jellyfin_hub.dart';
import '../servers/share_hub.dart';
import '../servers/suwayomi_hub.dart';
import '../settings/settings_destinations.dart';
import '../settings/widgets/settings_group.dart';
import '../settings/widgets/settings_page.dart';
import '../translation/translation_settings_screen.dart';

/// Tries the titles again and returns those still missing; null where the old data cannot be read again (iPhone,
/// whose library is the same file before and after).
final retryTitlesProvider = Provider<Future<List<String>> Function(List<String>)?>((ref) {
  if (!Platform.isAndroid) return null;
  return (names) async {
    final settings = await ref.read(settingsStoreProvider.future);
    final db = await ref.read(appDatabaseProvider.future);
    return (await createAndroidImporter(settings: settings)).retryTitles(db, names);
  };
});

/// What is still to fix. A login or server the user added again since goes away by itself.
final finishUpdateProvider = NotifierProvider<FinishUpdate, List<MigrationIssue>>(FinishUpdate.new);

class FinishUpdate extends Notifier<List<MigrationIssue>> {
  @override
  List<MigrationIssue> build() {
    final settings = ref.watch(settingsStoreProvider).value;
    if (settings == null) return const [];
    final all = loadMigrationIssues(settings);
    if (all.isEmpty) return const [];
    final fixed = {
      if (all.any((i) => i.area == MigrationArea.trackers || i.area == MigrationArea.account)) ..._loggedIn(),
      if (all.any((i) => i.area == MigrationArea.servers)) ..._servers(),
    };
    final left = [for (final i in all) ?_without(i, fixed)];
    if (left.length != all.length || _names(left) != _names(all)) unawaited(saveMigrationIssues(settings, left));
    return left;
  }

  static int _names(List<MigrationIssue> issues) => issues.fold(0, (n, i) => n + i.items.length);

  Set<String> _loggedIn() {
    final state = ref.watch(trackingManagerProvider);
    return {for (final t in TrackerId.values) if (state.isLoggedIn(t)) t.title};
  }

  Set<String> _servers() => {
    for (final s in ref.watch(jellyfinHubProvider).records) if (ref.read(jellyfinHubProvider.notifier).isSignedIn(s)) s.name,
    for (final s in ref.watch(shareHubProvider).records) if (ref.read(shareHubProvider.notifier).hasPassword(s)) s.name,
    for (final s in ref.watch(suwayomiHubProvider).records) if (ref.read(suwayomiHubProvider.notifier).hasPassword(s)) s.name,
    for (final s in ref.watch(bookServerStoreProvider).servers)
      if (s.userName.isEmpty || ref.read(bookServerStoreProvider.notifier).secretOf(s).isNotEmpty) s.name,
  };

  /// [issue] without the [fixed] names; null once every name is fixed.
  static MigrationIssue? _without(MigrationIssue issue, Set<String> fixed) {
    const automatic = {MigrationArea.trackers, MigrationArea.account, MigrationArea.servers};
    if (issue.items.isEmpty || !automatic.contains(issue.area)) return issue;
    final items = [for (final i in issue.items) if (!fixed.contains(i)) i];
    return items.isEmpty ? null : issue.withItems(items);
  }

  Future<void> _set(List<MigrationIssue> issues) async {
    state = issues;
    await saveMigrationIssues(await ref.read(settingsStoreProvider.future), issues);
  }

  Future<void> markDone(MigrationIssue issue) => _set([for (final i in state) if (!identical(i, issue)) i]);

  /// Tries [issue]'s titles again; returns how many are still missing.
  Future<int> retryTitles(MigrationIssue issue) async {
    final left = await ref.read(retryTitlesProvider)!(issue.items);
    await _set([
      for (final i in state)
        if (!identical(i, issue)) i else if (left.isNotEmpty) i.withItems(left),
    ]);
    return left.length;
  }
}

/// The card at the top of Settings; nothing once all is done.
class FinishUpdateSettingsGroup extends ConsumerWidget {
  const FinishUpdateSettingsGroup({super.key, required this.trailing});

  /// The count, drawn as the other Settings counts are.
  final Widget? Function(int count) trailing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(finishUpdateProvider).length;
    return SettingsGroup(
      children: [
        SettingsRow(
          title: context.l10n.coreFinishTitle,
          subtitle: context.l10n.coreFinishRow(count),
          icon: CupertinoIcons.exclamationmark_triangle_fill,
          symbol: 'exclamationmark.triangle.fill',
          color: CupertinoColors.systemOrange,
          trailing: trailing(count),
          identifier: 'settings.finishUpdate.row',
          onTap: () => pushSettingsPage(context, context.l10n.coreFinishTitle, const FinishUpdateScreen()),
        ),
      ],
    );
  }
}

class FinishUpdateScreen extends ConsumerStatefulWidget {
  const FinishUpdateScreen({super.key});

  @override
  ConsumerState<FinishUpdateScreen> createState() => _FinishUpdateScreenState();
}

class _FinishUpdateScreenState extends ConsumerState<FinishUpdateScreen> {
  bool _retrying = false;

  Future<void> _retry(MigrationIssue issue) async {
    setState(() => _retrying = true);
    var left = issue.items.length;
    try {
      left = await ref.read(finishUpdateProvider.notifier).retryTitles(issue);
    } catch (_) {
      // Still missing: said below.
    }
    if (!mounted) return;
    setState(() => _retrying = false);
    if (left == 0) return;
    await showCupertinoDialog<void>(
      context: context,
      builder: (dialog) => YorinAlertDialog(
        title: Text(dialog.l10n.coreFinishStillMissing(left)),
        actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(dialog), child: Text(dialog.l10n.commonOk))],
      ),
    );
  }

  /// The Search tab, from Settings or from over the whole app (after the welcome page).
  void _search() {
    final router = GoRouter.of(context);
    Navigator.of(context, rootNavigator: true).popUntil((route) => route.isFirst);
    router.go(Routes.search);
  }

  /// The button that fixes [issue], or null when there is no place for it.
  (String, VoidCallback)? _fix(MigrationIssue issue) {
    final l10n = context.l10n;
    void open(SettingsDestination d) => openSettingsDestination(context, ref, d);
    return switch (issue.area) {
      MigrationArea.titles when issue.items.isEmpty => null,
      MigrationArea.titles => ref.watch(retryTitlesProvider) == null
          ? (l10n.coreFinishFindTitles, _search)
          : (l10n.coreTryAgain, () => _retry(issue)),
      MigrationArea.trackers => (l10n.coreFinishLogIn, () => open(SettingsDestination.tracking)),
      MigrationArea.account when issue.items.any((n) => TrackerId.values.any((t) => t.title == n)) => (
        l10n.coreFinishLogIn,
        () => open(SettingsDestination.tracking),
      ),
      MigrationArea.account => (l10n.coreFinishAccount, () => open(SettingsDestination.account)),
      MigrationArea.servers => (l10n.coreFinishAddServer, () => open(SettingsDestination.sources)),
      MigrationArea.sources => (l10n.coreFinishOpenSources, () => open(SettingsDestination.sources)),
      MigrationArea.downloads => (l10n.coreFinishDownloads, () => open(SettingsDestination.downloadManager)),
      MigrationArea.translation => (
        l10n.coreFinishTranslation,
        () => pushSettingsPage(context, l10n.coreFinishTranslation, const TranslationSettingsScreen()),
      ),
      MigrationArea.settings => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final issues = ref.watch(finishUpdateProvider);
    final secondary = CupertinoColors.secondaryLabel.resolveFrom(context);
    return SettingsPage(
      title: l10n.coreFinishTitle,
      largeTitle: true,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(SettingsMetrics.margin + 4, 0, SettingsMetrics.margin + 4, 4),
          child: Text(issues.isEmpty ? l10n.coreFinishAllDone : l10n.coreFinishIntro, style: IosType.subheadline.copyWith(color: secondary)),
        ),
        if (issues.isNotEmpty)
          SettingsGroup(
            header: l10n.coreFinishNeedsYou,
            footer: l10n.coreFinishFooter,
            children: [
              for (final issue in issues)
                _IssueRow(
                  issue: issue,
                  fix: _fix(issue),
                  busy: _retrying,
                  onDone: () => ref.read(finishUpdateProvider.notifier).markDone(issue),
                ),
            ],
          ),
      ],
    );
  }
}

class _IssueRow extends StatelessWidget {
  const _IssueRow({required this.issue, required this.fix, required this.busy, required this.onDone});

  final MigrationIssue issue;
  final (String, VoidCallback)? fix;
  final bool busy;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final secondary = CupertinoColors.secondaryLabel.resolveFrom(context);
    final fix = this.fix;
    return Padding(
      padding: const EdgeInsets.all(SettingsMetrics.inset),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: ExcludeSemantics(child: Icon(CupertinoIcons.exclamationmark_triangle_fill, size: 18, color: Color(0xFFFF9500))),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(issue.message, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                if (issue.items.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(issue.items.join('\n'), style: IosType.footnote.copyWith(color: secondary)),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    if (fix != null)
                      CupertinoButton(
                        color: palette.primary,
                        disabledColor: palette.primary.withValues(alpha: 0.4),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        minimumSize: const Size(44, 44),
                        borderRadius: BorderRadius.circular(12),
                        onPressed: busy ? null : fix.$2,
                        child: Text(fix.$1, style: IosType.subheadline.semibold.copyWith(color: palette.onPrimary)),
                      ),
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      minimumSize: const Size(44, 44),
                      onPressed: busy ? null : onDone,
                      child: Text(
                        context.l10n.coreFinishMarkDone,
                        style: IosType.subheadline.semibold.copyWith(color: palette.readableAccent(palette.background)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
