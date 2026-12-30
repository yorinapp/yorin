/// Settings › Library › Import from trackers (iOS `TrackerImportView`): load the lists, preview and pick status lists,
/// import with progress and Stop, then the results.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/theme.dart';
import '../../../design/widgets/bottom_inset.dart';
import '../../../design/widgets/yorin_nav_bar.dart';
import '../../account/widgets/account_widgets.dart' show AccountListRow, accountRowCaptionStyle, accountRowTitleStyle;
import '../../search/global_search_screen.dart' show openGlobalSearch;
import '../../../l10n/l10n.dart';
import '../../settings/widgets/settings_controls.dart';
import '../../settings/widgets/settings_group.dart';
import '../../settings/widgets/settings_page.dart';
import 'tracker_import_logic.dart';
import 'tracker_importer.dart';
import '../../../design/widgets/page_sheet.dart';

/// The localized name of a kind of tracker list ([TrackerImportKind.title] is the English one).
String trackerImportKindTitle(L10n l10n, TrackerImportKind kind) => switch (kind) {
      TrackerImportKind.manga => l10n.trackingImportKindManga,
      TrackerImportKind.anime => l10n.trackingImportKindAnime,
      TrackerImportKind.movie => l10n.trackingImportKindMovies,
      TrackerImportKind.show => l10n.trackingImportKindShows,
    };

/// The Import section's "Import from trackers" row (iOS `ImportSettingsSection`), above the Stremio row.
class TrackerImportRow extends StatelessWidget implements SettingsRowLeading {
  const TrackerImportRow({super.key});

  @override
  bool get hasIcon => true;

  @override
  Widget build(BuildContext context) => SettingsRow(
    title: context.l10n.trackingImportFromTrackers,
    icon: CupertinoIcons.square_arrow_down,
    color: CupertinoColors.systemBlue,
    onTap: () => pushSettingsPage(context, context.l10n.trackingImportFromTrackers, const TrackerImportScreen()),
  );
}

class TrackerImportScreen extends ConsumerStatefulWidget {
  const TrackerImportScreen({super.key});

  @override
  ConsumerState<TrackerImportScreen> createState() => _TrackerImportScreenState();
}

class _TrackerImportScreenState extends ConsumerState<TrackerImportScreen> {
  late final TrackerImporter _importer = ref.read(trackerImporterProvider);
  bool _previewShown = false;

  @override
  void initState() {
    super.initState();
    _importer.addListener(_changed);
  }

  @override
  void dispose() {
    _importer.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    if (_importer.phase is TrackerImportPreview && !_previewShown) {
      _previewShown = true;
      _showPreview();
    }
  }

  /// The preview as a sheet; swiping it away resets, as iOS's `.sheet` binding does.
  Future<void> _showPreview() async {
    await Navigator.of(context, rootNavigator: true).push(
      pageSheetRoute<void>((_) => const _TrackerImportPreview()),
    );
    _previewShown = false;
    if (_importer.phase is TrackerImportPreview) _importer.reset();
  }

  @override
  Widget build(BuildContext context) {
    final importer = _importer;
    final trackers = importer.trackers;
    final phase = importer.phase;
    return SettingsPage(
      title: context.l10n.trackingImportFromTrackers,
      largeTitle: false,
      children: [
        if (trackers.isEmpty)
          SettingsGroup(
            hasLeading: false,
            children: [
              AccountListRow(
                title: Text(
                  context.l10n.trackingImportLogIn,
                  style: accountRowTitleStyle(context, color: settingsSecondaryLabel(context)),
                ),
              ),
            ],
          )
        else
          SettingsGroup(
            header: trackers.map((t) => t.title).join(', '),
            footer: context.l10n.trackingImportFooter,
            hasLeading: false,
            children: switch (phase) {
              TrackerImportLoading() => [
                AccountListRow(
                  leading: const CupertinoActivityIndicator(),
                  leadingWidth: 20,
                  spacing: 8,
                  title: Text(
                    context.l10n.trackingImportLoading(importer.current),
                    style: accountRowTitleStyle(context, color: settingsSecondaryLabel(context)),
                  ),
                ),
                SettingsButtonRow(title: context.l10n.trackingImportStop, destructive: true, onTap: importer.cancel),
              ],
              TrackerImportImporting(:final done, :final total) => [
                _Progress(done: done, total: total, current: importer.current),
                SettingsButtonRow(title: context.l10n.trackingImportStop, destructive: true, onTap: importer.cancel),
              ],
              _ => [
                SettingsButtonRow(
                  title: context.l10n.trackingImportLoadLists,
                  icon: CupertinoIcons.square_arrow_down,
                  onTap: () => importer.load(),
                ),
              ],
            },
          ),
        if (importer.errors.isNotEmpty)
          SettingsGroup(
            hasLeading: false,
            children: [
              for (final error in importer.errors)
                AccountListRow(
                  leading: const Icon(CupertinoIcons.exclamationmark_triangle_fill, size: 17, color: CupertinoColors.systemRed),
                  leadingWidth: 17,
                  spacing: 8,
                  title: Text(
                    error,
                    style: CupertinoTheme.of(context).textTheme.textStyle.copyWith(
                      fontSize: 13,
                      color: CupertinoColors.systemRed.resolveFrom(context),
                    ),
                  ),
                ),
            ],
          ),
        if (phase is TrackerImportFinished) ..._results(importer),
      ],
    );
  }

  List<Widget> _results(TrackerImporter importer) {
    Widget value(String title, int count) => SettingsRow(title: title, detail: '$count');
    final l10n = context.l10n;
    return [
      SettingsGroup(
        header: l10n.trackingImportDone,
        hasLeading: false,
        children: [
          value(l10n.trackingImportAdded, importer.added.length),
          value(l10n.trackingImportLinked, importer.linked.length),
          value(l10n.trackingImportAlreadyThere, importer.alreadyThere),
          value(l10n.trackingImportNotFound, importer.notFound.length),
        ],
      ),
      ?_outcomes(l10n.trackingImportNotFound, importer.notFound, searchable: true),
      ?_outcomes(l10n.trackingImportAdded, importer.added, searchable: false),
      ?_outcomes(l10n.trackingImportLinked, importer.linked, searchable: false),
    ];
  }

  Widget? _outcomes(String title, List<TrackerImportOutcome> outcomes, {required bool searchable}) {
    if (outcomes.isEmpty) return null;
    final base = CupertinoTheme.of(context).textTheme.textStyle;
    return SettingsGroup(
      header: title,
      hasLeading: false,
      children: [
        for (final outcome in outcomes)
          AccountListRow(
            minHeight: SettingsMetrics.subtitleRowHeight,
            title: Text(
              outcome.title,
              style: base.copyWith(fontSize: 15, height: 20 / 15, fontWeight: FontWeight.w600, color: context.palette.onSurface),
            ),
            subtitle: Text(
              searchable ? context.l10n.trackingImportSearchManually(trackerImportKindTitle(context.l10n, outcome.kind)) : trackerImportKindTitle(context.l10n, outcome.kind),
              style: accountRowCaptionStyle(context),
            ),
            trailing: searchable ? const SettingsChevron() : null,
            onTap: searchable ? () => openGlobalSearch(context, outcome.title) : null,
          ),
      ],
    );
  }
}

/// `ProgressView(value:total:) { "Importing n of total" } currentValueLabel: { current }`.
class _Progress extends StatelessWidget {
  const _Progress({required this.done, required this.total, required this.current});
  final int done;
  final int total;
  final String current;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: SettingsMetrics.inset, vertical: 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(context.l10n.trackingImportProgress(done + 1, total), style: accountRowTitleStyle(context)),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: SizedBox(
              height: 4,
              child: Stack(
                children: [
                  Container(color: palette.onSurface.withValues(alpha: 0.12)),
                  FractionallySizedBox(
                    widthFactor: (done / (total < 1 ? 1 : total)).clamp(0.0, 1.0),
                    child: Container(color: palette.primary),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(current, maxLines: 1, overflow: TextOverflow.ellipsis, style: accountRowCaptionStyle(context)),
        ],
      ),
    );
  }
}

/// The preview: counts per kind and status, a switch per status list (iOS `TrackerImportPreview`).
class _TrackerImportPreview extends ConsumerStatefulWidget {
  const _TrackerImportPreview();

  @override
  ConsumerState<_TrackerImportPreview> createState() => _TrackerImportPreviewState();
}

class _TrackerImportPreviewState extends ConsumerState<_TrackerImportPreview> {
  late final TrackerImporter _importer = ref.read(trackerImporterProvider);

  @override
  void initState() {
    super.initState();
    _importer.addListener(_changed);
  }

  @override
  void dispose() {
    _importer.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final importer = _importer;
    final counts = importer.counts;
    final selected = importer.selection.length;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        middle: Text(context.l10n.trackingImportFromTrackers),
        automaticallyImplyLeading: false,
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () {
            importer.reset();
            Navigator.of(context).pop();
          },
          child: Text(context.l10n.commonCancel),
        ),
        trailing: Semantics(
          identifier: 'tracker-import-start',
          child: CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: selected == 0
                ? null
                : () {
                    importer.start();
                    Navigator.of(context).pop();
                  },
            child: Text(context.l10n.trackingImportCount(selected), style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32).plusBottomInset(context),
          children: [
            for (final kind in TrackerImportKind.values)
              if (counts[kind] case final statuses? when statuses.isNotEmpty)
                SettingsGroup(
                  header: trackerImportKindTitle(context.l10n, kind),
                  hasLeading: false,
                  children: [
                    for (final status in TrackerImportStatus.values)
                      if (statuses[status] case final count?)
                        SettingsSwitchRow(
                          title: '${status.category(kind)}  ·  $count',
                          value: importer.chosen[kind]?.contains(status) == true,
                          onChanged: (on) => importer.setChosen(kind, status, on),
                        ),
                  ],
                ),
          ],
        ),
      ),
    );
  }
}
