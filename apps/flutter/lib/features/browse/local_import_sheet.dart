/// Importing into the local source (iOS `LocalImporter` + `LocalImportSheet`): the Files picker for CBZ and ZIP
/// archives and images (several at once), then a sheet that reviews what was picked, asks for the series name for
/// loose chapters, copies with progress and lists what failed.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:file_picker/file_picker.dart';

import '../../design/theme.dart';
import '../../design/widgets/detent_sheet.dart';
import '../../design/widgets/glass.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/sf_symbol.dart';
import '../../sources/local/local_import.dart';
import '../../sources/local/local_source.dart';
import '../settings/widgets/settings_controls.dart' show showSettingsAlert;
import '../settings/widgets/settings_group.dart';
import '../../design/widgets/sheet_insets.dart';
import '../../l10n/l10n.dart';

/// The Files picker, then the import sheet. [finished] gets the series folders written to. (The Files picker here
/// picks files; a folder of a series is imported from the Files app's own "Open in".)
Future<void> pickLocalImport(BuildContext context, {required void Function(List<String> series) finished}) async {
  List<PlatformFile> files;
  try {
    files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: [...LocalMangaSource.archiveExtensions, ...LocalMangaSource.imageExtensions],
    );
  } on Object catch (error) {
    if (context.mounted) await showSettingsAlert(context, title: context.l10n.browseImportOpenFailed, message: '$error');
    return;
  }
  final paths = [for (final f in files) ?f.path];
  if (paths.isEmpty || !context.mounted) return;
  await showDetentSheet<void>(context, builder: (_) => LocalImportSheet(paths: paths, finished: finished));
}

class LocalImportSheet extends StatefulWidget {
  const LocalImportSheet({super.key, required this.paths, required this.finished});
  final List<String> paths;
  final void Function(List<String> series) finished;

  @override
  State<LocalImportSheet> createState() => _LocalImportSheetState();
}

class _LocalImportSheetState extends State<LocalImportSheet> {
  LocalImportPlan? _plan;
  final _name = TextEditingController();
  (int, int)? _progress;
  LocalImportOutcome? _outcome;

  @override
  void initState() {
    super.initState();
    final plan = LocalImport.plan(widget.paths);
    _plan = plan;
    _name.text = plan.suggestedName;
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _canImport {
    final plan = _plan;
    if (plan == null || plan.isEmpty) return false;
    return !plan.needsName || _name.text.trim().isNotEmpty;
  }

  Future<void> _start() async {
    final plan = _plan;
    if (plan == null) return;
    final root = await LocalMangaSource().folder();
    setState(() => _progress = (0, plan.stepCount));
    final outcome = await LocalImport.perform(
      plan,
      seriesName: _name.text.trim(),
      root: root.path,
      progress: (done, total) {
        if (mounted) setState(() => _progress = (done, total));
      },
    );
    if (mounted) setState(() => _outcome = outcome);
  }

  @override
  Widget build(BuildContext context) {
    final outcome = _outcome;
    final progress = _progress;
    final plan = _plan;
    Widget? leading;
    Widget? trailing;
    if (outcome != null) {
      trailing = _BarCapsule(
        label: context.l10n.commonDone,
        bold: true,
        onPressed: () {
          Navigator.of(context).pop();
          widget.finished(outcome.series);
        },
      );
    } else if (progress == null) {
      leading = _BarCapsule(label: context.l10n.commonCancel, onPressed: () => Navigator.of(context).pop());
      trailing = _BarCapsule(label: context.l10n.browseImport, bold: true, onPressed: _canImport ? _start : null);
    }
    return PopScope(
      // `.interactiveDismissDisabled` while copying.
      canPop: progress == null || outcome != null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetToolbar(title: context.l10n.browseImportTitle, leading: leading, trailing: trailing),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 40),
              children: [
                if (outcome != null)
                  ..._results(outcome)
                else if (progress != null)
                  _copying(progress)
                else if (plan != null)
                  ..._review(plan),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _label(String text, String symbol, IconData fallback, {Color? color, Color? iconColor}) {
    final palette = context.palette;
    return SettingsRowBody(
      minHeight: SettingsMetrics.rowHeight,
      padding: const EdgeInsets.fromLTRB(13.3, 11, SettingsMetrics.inset, 11),
      child: Row(
        children: [
          SizedBox(
            width: 29,
            child: Center(child: SfSymbol(symbol, size: 17, color: iconColor ?? palette.primary, fallback: fallback)),
          ),
          const SizedBox(width: 15),
          Expanded(
            child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.body.copyWith(color: color ?? palette.onSurface)),
          ),
        ],
      ),
    );
  }

  IconData _icon(LocalImportKind kind) => switch (kind) {
    LocalImportKind.archive => CupertinoIcons.doc_on_doc,
    LocalImportKind.chapterFolder => CupertinoIcons.folder,
    LocalImportKind.seriesFolder => CupertinoIcons.book,
    LocalImportKind.image => CupertinoIcons.photo,
  };

  String _symbol(LocalImportKind kind) => switch (kind) {
    LocalImportKind.archive => 'doc.zipper',
    LocalImportKind.chapterFolder => 'folder',
    LocalImportKind.seriesFolder => 'books.vertical',
    LocalImportKind.image => 'photo',
  };

  List<Widget> _review(LocalImportPlan plan) {
    final palette = context.palette;
    return [
      if (plan.needsName)
        SettingsGroup(
          header: context.l10n.browseImportSeries,
          footer: context.l10n.browseImportSeriesFooter,
          children: [
            SettingsRowBody(
              minHeight: SettingsMetrics.rowHeight,
              child: CupertinoTextField.borderless(
                controller: _name,
                placeholder: context.l10n.browseImportSeriesName,
                textCapitalization: TextCapitalization.words,
                padding: EdgeInsets.zero,
                style: IosType.body.copyWith(color: palette.onSurface),
              ),
            ),
            for (final item in plan.loose) _label(item.name, _symbol(item.kind), _icon(item.kind)),
          ],
        ),
      if (plan.seriesFolders.isNotEmpty)
        SettingsGroup(
          header: context.l10n.browseImportSeriesFolders,
          footer: context.l10n.browseImportSeriesFoldersFooter,
          children: [for (final item in plan.seriesFolders) _label(item.name, _symbol(item.kind), _icon(item.kind))],
        ),
      if (plan.unsupported.isNotEmpty)
        SettingsGroup(
          header: context.l10n.browseImportSkipped,
          footer: context.l10n.browseImportSkippedFooter,
          children: [
            for (final path in plan.unsupported)
              _label(
                LocalImport.nameOf(path),
                'xmark.circle',
                CupertinoIcons.xmark_circle,
                color: palette.secondaryText,
                iconColor: palette.secondaryText,
              ),
          ],
        ),
    ];
  }

  Widget _copying((int, int) progress) {
    final palette = context.palette;
    final (done, total) = progress;
    return SettingsGroup(
      hasLeading: false,
      children: [
        SettingsRowBody(
          minHeight: SettingsMetrics.rowHeight,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.l10n.browseImportCopying((done + 1).clamp(0, total), total), style: IosType.body.copyWith(color: palette.onSurface)),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: SizedBox(
                  height: 4,
                  child: LinearProgress(value: total == 0 ? 0 : done / total),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _results(LocalImportOutcome outcome) {
    final palette = context.palette;
    final ok = outcome.failures.isEmpty;
    final tint = ok ? palette.primary : CupertinoColors.systemOrange.resolveFrom(context);
    return [
      SettingsGroup(
        children: [
          _label(
            context.l10n.browseImportedCount(outcome.imported),
            ok ? 'checkmark.circle.fill' : 'exclamationmark.circle.fill',
            ok ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.exclamationmark_circle_fill,
            color: tint,
            iconColor: tint,
          ),
          for (final name in outcome.series) _label(name, 'books.vertical', CupertinoIcons.book),
        ],
      ),
      if (outcome.failures.isNotEmpty)
        SettingsGroup(
          header: context.l10n.browseImportFailed,
          hasLeading: false,
          children: [
            for (final failure in outcome.failures)
              SettingsRowBody(
                minHeight: SettingsMetrics.rowHeight,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(failure.name, style: IosType.body.copyWith(color: palette.onSurface)),
                    const SizedBox(height: 2),
                    Text(failure.message, style: IosType.caption.copyWith(color: palette.secondaryText)),
                  ],
                ),
              ),
          ],
        ),
    ];
  }
}

/// A determinate progress bar (SwiftUI's linear `ProgressView`): the accent over a faint track.
class LinearProgress extends StatelessWidget {
  const LinearProgress({super.key, required this.value});
  final double value;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return LayoutBuilder(
      builder: (context, box) => Stack(
        children: [
          Container(color: palette.onSurface.withValues(alpha: 0.12)),
          Container(width: box.maxWidth * value.clamp(0, 1), color: palette.primary),
        ],
      ),
    );
  }
}

/// A sheet's toolbar item as iOS 26 draws it: a neutral glass capsule with the label in the accent; dimmed when
/// disabled.
class _BarCapsule extends StatelessWidget {
  const _BarCapsule({required this.label, required this.onPressed, this.bold = false});
  final String label;
  final VoidCallback? onPressed;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final enabled = onPressed != null;
    final color = enabled ? palette.readableAccent(palette.background) : CupertinoColors.tertiaryLabel.resolveFrom(context);
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: SizedBox(
          height: 44,
          child: LiquidGlass(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Center(
                widthFactor: 1,
                child: Text(label, style: (bold ? IosType.body.semibold : IosType.body).copyWith(color: color)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
