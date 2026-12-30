import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/backup/backup_providers.dart';
import '../../data/backup/backup_parts.dart';
import '../../data/backup/backup_service.dart';
import '../../data/downloads/storage_location.dart';
import '../../data/settings/setting_keys.dart';
import '../../data/settings/settings_providers.dart';
import '../../design/theme.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/states.dart' show describeError;
import '../../l10n/l10n.dart';
import '../../sources/manga_source.dart';
import '../settings/settings_format.dart';
import '../settings/settings_providers.dart' show stringSettingProvider;
import '../settings/widgets/settings_controls.dart';
import '../settings/widgets/settings_group.dart';
import '../settings/widgets/settings_page.dart';
import '../account/sync/folder_sync_controller.dart' show folderSyncControllerProvider;
import '../novels/reader/novel_reader_storage.dart' show novelReaderStorageProvider;
import '../notifications/notification_providers.dart' show backupNotifierProvider;
import 'automatic_backups.dart';
import 'library_csv_export.dart';
import 'backup_files.dart';
import 'paperback_backup.dart';
import 'backup_parts_screen.dart';
import 'paperback_restore_screen.dart';

/// What the page shows for a failure: the message alone, as iOS shows `error.localizedDescription` (no Dart
/// "Exception: " prefix, no platform-channel wrapper).
String backupErrorText(Object error) => error is PlatformException ? (error.message ?? error.code) : describeError(error);

/// J2K's Backup and restore (iOS `BackupSettingsView`): automatic backups to a folder (iCloud Drive syncs them),
/// backups in that folder to restore with a tap, and manual create and restore with any file.
class BackupSettingsScreen extends ConsumerStatefulWidget {
  const BackupSettingsScreen({super.key});

  @override
  ConsumerState<BackupSettingsScreen> createState() => _BackupSettingsScreenState();
}

class _BackupSettingsScreenState extends ConsumerState<BackupSettingsScreen> {
  List<BackupFile> _files = const [];
  bool _working = false;
  String? _error;
  BackupRestoreOutcome? _outcome;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final files = await ref.read(automaticBackupsProvider.notifier).backups();
    if (mounted) setState(() => _files = files);
  }

  Future<void> _run(Future<void> Function() body, {bool restore = false}) async {
    setState(() => _working = true);
    final notifier = ref.read(backupNotifierProvider);
    if (restore) unawaited(notifier.started(restore: true));
    var ok = false;
    try {
      await body();
      ok = true;
      if (mounted) setState(() => _error = null);
    } catch (error) {
      if (mounted) setState(() => _error = backupErrorText(error));
    } finally {
      if (restore) unawaited(notifier.finished(restore: true, ok: ok));
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _backUpNow() => _run(() async {
    await ref.read(automaticBackupsProvider.notifier).backUpNow();
    await _refresh();
  });

  Future<void> _export() async {
    // Android asks which parts go in (native Create backup); elsewhere the whole library goes.
    BackupParts? parts;
    if (hasBackupPartsPages) {
      final store = ref.read(settingsStoreProvider).value;
      parts = await askBackupParts(
        context,
        initial: BackupParts(novels: store?.get(SettingKeys.backupIncludeNovels) ?? true),
      );
      if (parts == null) return;
    }
    await _run(() async {
      final bytes = await ref.read(automaticBackupsProvider.notifier).buildBytes(parts: parts);
      await ref.read(backupFilesPortProvider).saveFile(backupFileName(), bytes);
    });
  }

  /// Android asks which parts to bring back (native Restore backup); null elsewhere restores everything.
  /// [cancelled] is true when the user went back.
  Future<({RestoreParts? parts, bool cancelled})> _askRestoreParts() async {
    if (!hasBackupPartsPages) return (parts: null, cancelled: false);
    final store = ref.read(settingsStoreProvider).value;
    final parts = await askRestoreParts(
      context,
      initial: RestoreParts(novels: store?.get(SettingKeys.restoreIncludeNovels) ?? true),
    );
    return (parts: parts, cancelled: parts == null);
  }

  Future<void> _pickAndRestore() async {
    PickedFile? file;
    try {
      file = await ref.read(backupFilesPortProvider).pickBackupFile();
    } catch (error) {
      setState(() => _error = backupErrorText(error));
      return;
    }
    if (file == null) return;
    final ask = await _askRestoreParts();
    if (ask.cancelled) return;
    await _restoreBytes(file.bytes, parts: ask.parts);
  }

  Future<void> _restoreFile(BackupFile file) async {
    final ask = await _askRestoreParts();
    if (ask.cancelled) return;
    await _run(() async {
      final bytes = await ref.read(automaticBackupsProvider.notifier).read(file.path);
      await _restoreBytes(bytes, wrap: false, parts: ask.parts);
    }, restore: true);
  }

  Future<void> _restoreBytes(List<int> bytes, {bool wrap = true, RestoreParts? parts}) async {
    Future<void> body() async {
      final service = ref.read(backupServiceProvider);
      final store = ref.read(settingsStoreProvider).value;
      if (PaperbackBackup.isPaperback(bytes)) {
        final installed = [for (final s in ref.read(sourcesProvider)) (id: s.id, name: s.name)];
        final import = PaperbackBackup.read(bytes, installed: installed);
        await service.restore(import.backup, includeNovels: false);
        if (!mounted) return;
        setState(() => _outcome = null);
        await showPaperbackRestore(context, import);
        return;
      }
      final restoresNovels = parts?.novels ?? store?.get(SettingKeys.restoreIncludeNovels) ?? true;
      final restored = await service.restoreFile(bytes, includeNovels: restoresNovels, parts: parts);
      // The novel reader keeps its look outside the settings store (iOS `NovelReaderSettingsStore.applyBackup`), and
      // takes the backup's only with "Restore books" on (iOS `NovelBackupPreferences.restoresNovels()`).
      if (restoresNovels) ref.read(novelReaderStorageProvider).applyBackup(restored.result.settings);
      if (mounted) setState(() => _outcome = restored);
    }

    if (wrap) {
      await _run(body, restore: true);
    } else {
      await body();
    }
  }

  Future<void> _chooseFolder() async {
    try {
      final path = await ref.read(backupFilesPortProvider).pickFolder();
      if (path == null) return;
      await ref.read(automaticBackupsProvider.notifier).setFolder(path);
      await _refresh();
    } catch (error) {
      if (mounted) setState(() => _error = backupErrorText(error));
    }
  }

  /// Android's Storage location (`SettingsDataScreen`): the system's folder picker; what is in the folder is copied in.
  Future<void> _chooseStorage() async {
    try {
      await chooseStorageLocation(ref);
    } on PlatformException {
      if (mounted) setState(() => _error = context.l10n.backupStorageNoPicker);
    } catch (error) {
      if (mounted) setState(() => _error = backupErrorText(error));
    }
  }

  String _automaticFooter(L10n l10n, AutoBackupState backups) {
    final last = backups.lastBackup;
    final next = backups.nextBackup;
    final status = [
      last == null ? l10n.backupStatusNone : l10n.backupStatusLast(relativeTime(last)),
      if (next != null)
        next.isBefore(DateTime.now()) ? l10n.backupStatusNextOnOpen : l10n.backupStatusNextAt(relativeTime(next)),
    ].join(' ');
    return l10n.backupAutomaticFooter(defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'other', status);
  }

  /// A backup in the folder: `doc.fill` in the tint at title3, the name (middle-truncated) and its size.
  Widget _fileRow(BuildContext context, BackupFile file) {
    final palette = context.palette;
    final base = CupertinoTheme.of(context).textTheme.textStyle;
    final tint = palette.readableAccent(settingsCardColor(context));
    return SettingsRowBody(
      minHeight: SettingsMetrics.subtitleRowHeight,
      onTap: () => _restoreFile(file),
      child: Row(
        children: [
          Icon(CupertinoIcons.doc_fill, size: 22, color: tint),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  file.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  // Inside the Button: `.primary` and `.secondary` are the tint's levels.
                  style: base.copyWith(fontSize: 17, height: 22 / 17, letterSpacing: -0.43, color: tint),
                ),
                const SizedBox(height: 2),
                Text(
                  formattedSize(file.size),
                  style: base.copyWith(fontSize: 12, height: 16 / 12, color: tint.withValues(alpha: 0.5)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// `Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red)`.
  Widget _errorRow(BuildContext context, String error) {
    final red = CupertinoColors.systemRed.resolveFrom(context);
    return SettingsLabelRow(title: error, color: red, leading: Icon(CupertinoIcons.exclamationmark_triangle, size: 20, color: red));
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final backups = ref.watch(automaticBackupsProvider);
    final notifier = ref.read(automaticBackupsProvider.notifier);
    final ready = ref.watch(settingsStoreProvider).hasValue;
    final includeNovels = ref.watch(boolSettingProvider(SettingKeys.backupIncludeNovels));
    final fullChapters = ref.watch(boolSettingProvider(SettingKeys.backupFullNovelChapters));
    final restoreNovels = ref.watch(boolSettingProvider(SettingKeys.restoreIncludeNovels));
    Future<void> setFlag(BoolKey k, bool v) => ref.read(boolSettingProvider(k).notifier).set(v);
    final working = _working || backups.working;
    final syncFolder = ref.watch(folderSyncControllerProvider).folderPath;
    final intervals = {...automaticBackupIntervals, backups.interval}.toList()..sort();
    final l10n = context.l10n;
    final folderName = backups.folderName(l10n);

    return SettingsPage(
      title: l10n.backupTitle,
      children: [
        _BackupHero(
          lastBackup: backups.lastBackup,
          location: folderName,
          working: working,
          onBackUp: _backUpNow,
        ),
        SettingsGroup(
          header: l10n.backupAutomaticHeader,
          footer: _automaticFooter(l10n, backups),
          hasLeading: false,
          children: [
            SettingsPickerRow<int>(
              title: l10n.backupAutomaticInterval,
              value: backups.interval,
              options: [for (final h in intervals) (h, h == 0 ? l10n.commonOff : libraryIntervalTitle(h))],
              onChanged: notifier.setInterval,
            ),
            SettingsStepperRow(
              title: l10n.backupKeepCount(backups.slots),
              value: backups.slots,
              min: automaticBackupSlotRange.min,
              max: automaticBackupSlotRange.max,
              onChanged: notifier.setSlots,
            ),
            // A Button around LabeledContent: the title takes the tint, the value stays secondary.
            SettingsRow(
              title: l10n.backupLocation,
              titleColor: palette.readableAccent(settingsCardColor(context)),
              detail: folderName,
              chevron: false,
              onTap: _chooseFolder,
            ),
            // The sync folder, suggested as the backup location when folder sync is set up.
            if (syncFolder != null && !backups.usesPickedFolder)
              SettingsButtonRow(
                title: l10n.backupUseSyncFolder(ref.watch(folderSyncControllerProvider).folderName ?? ''),
                icon: CupertinoIcons.cloud,
                onTap: () async {
                  await notifier.setFolder(syncFolder);
                  await _refresh();
                },
              ),
            if (backups.usesPickedFolder)
              SettingsButtonRow(
                title: l10n.backupUseThisDevice(localDeviceNoun()),
                onTap: () async {
                  await notifier.setFolder(null);
                  await _refresh();
                },
              ),
          ],
        ),
        // Android's Data > Storage location.
        if (defaultTargetPlatform == TargetPlatform.android)
          SettingsGroup(
            footer: l10n.backupStorageLocationInfo,
            hasLeading: false,
            children: [
              Builder(
                builder: (context) {
                  final tree = ref.watch(stringSettingProvider(SettingKeys.androidStorageDir));
                  return SettingsRow(
                    title: l10n.backupStorageLocation,
                    detail: tree.isEmpty ? l10n.backupStorageLocationNone : StorageLocation.displayName(tree),
                    chevron: true,
                    onTap: _chooseStorage,
                  );
                },
              ),
            ],
          ),
        // Android's Data > Export library as CSV (`LibraryExporter`).
        if (defaultTargetPlatform == TargetPlatform.android)
          SettingsGroup(
            hasLeading: false,
            children: [
              SettingsButtonRow(title: l10n.backupExportCsv, onTap: () => exportLibraryCsv(context, ref)),
            ],
          ),
        SettingsGroup(
          header: l10n.backupBooksHeader,
          footer: l10n.backupBooksFooter,
          hasLeading: false,
          children: [
            SettingsSwitchRow(
              title: l10n.backupBooksInBackups,
              value: includeNovels,
              onChanged: ready ? (on) => setFlag(SettingKeys.backupIncludeNovels, on) : null,
            ),
            SettingsSwitchRow(
              title: l10n.backupEveryNovelChapter,
              value: fullChapters,
              onChanged: ready && includeNovels ? (on) => setFlag(SettingKeys.backupFullNovelChapters, on) : null,
            ),
            SettingsSwitchRow(
              title: l10n.backupRestoreBooks,
              value: restoreNovels,
              onChanged: ready ? (on) => setFlag(SettingKeys.restoreIncludeNovels, on) : null,
            ),
          ],
        ),
        SettingsGroup(
          header: l10n.backupRestoreHeader,
          footer: l10n.backupRestoreFooter,
          hasLeading: false,
          children: [
            if (_files.isEmpty)
              SettingsRow(title: l10n.backupNoBackupsIn(folderName), titleColor: settingsSecondaryLabel(context), chevron: false),
            // Only the Export section is `.disabled(working)`: the backups and "Restore from another file…" stay
            // tappable.
            for (final file in _files) _fileRow(context, file),
            SettingsButtonRow(
              title: l10n.backupRestoreFromFile,
              icon: CupertinoIcons.folder,
              color: CupertinoColors.systemBlue,
              onTap: _pickAndRestore,
            ),
          ],
        ),
        SettingsGroup(
          hasLeading: false,
          footer: l10n.backupExportFooter,
          children: [
            SettingsButtonRow(
              title: l10n.backupExport,
              icon: CupertinoIcons.share,
              color: CupertinoColors.systemBlue,
              onTap: working ? null : _export,
            ),
          ],
        ),
        // `ProgressView("Working…")`: the spinner centred above its label.
        if (working)
          SettingsGroup(
            hasLeading: false,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: SettingsMetrics.inset, vertical: 11),
                child: Column(
                  key: const ValueKey('backup.working'),
                  spacing: 8,
                  children: [
                    const CupertinoActivityIndicator(),
                    Text(
                      l10n.backupWorking,
                      style: TextStyle(fontSize: 17, letterSpacing: -0.43, color: settingsSecondaryLabel(context)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        if (_error != null)
          SettingsGroup(children: [_errorRow(context, _error!)])
        else if (backups.lastError != null)
          SettingsGroup(
            header: l10n.backupLastAutomaticFailed,
            // iOS `date.formatted(date: .abbreviated, time: .shortened)`.
            footer: backups.lastErrorDate == null
                ? null
                : formattedDateTime(backups.lastErrorDate!, use24Hour: MediaQuery.alwaysUse24HourFormatOf(context)),
            children: [_errorRow(context, backups.lastError!)],
          ),
        if (_outcome != null) RestoreSummary(outcome: _outcome!),
      ],
    );
  }
}

/// The top of the backup page: when the last backup ran, where backups go, and a button to back up now (iOS
/// `BackupHero`: `themedCard(padding: 18)` on a clear row, so the list's 26 pt corners).
class _BackupHero extends StatelessWidget {
  const _BackupHero({required this.lastBackup, required this.location, required this.working, required this.onBackUp});

  final DateTime? lastBackup;
  final String location;
  final bool working;
  final VoidCallback onBackUp;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final base = CupertinoTheme.of(context).textTheme.textStyle;
    final l10n = context.l10n;
    final local = l10n.backupOnThisDevice(localDeviceNoun());
    return SettingsGroup(
      children: [
        Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            children: [
              SizedBox(
                height: 37,
                child: Center(child: BackupDriveGlyph(color: palette.primary, size: const Size(46.7, 31.3))),
              ),
              const SizedBox(height: 12),
              Text(
                lastBackup == null ? l10n.backupHeroNoBackups : l10n.backupHeroLastBackup(relativeTime(lastBackup!)),
                textAlign: TextAlign.center,
                style: base.copyWith(fontSize: 17, height: 22 / 17, letterSpacing: -0.43, fontWeight: FontWeight.w600, color: palette.onSurface),
              ),
              const SizedBox(height: 3),
              Text(
                location == local ? l10n.backupHeroSavedOnDevice(localDeviceNoun()) : l10n.backupHeroSavedTo(location),
                textAlign: TextAlign.center,
                style: base.copyWith(fontSize: 15, height: 20 / 15, letterSpacing: -0.23, color: settingsSecondaryLabel(context)),
              ),
              const SizedBox(height: 12),
              _ProminentButton(
                color: palette.primary,
                onPressed: working ? null : onBackUp,
                child: working
                    ? CupertinoActivityIndicator(color: palette.onPrimary)
                    : Text(
                        l10n.backupBackUpNow,
                        style: base.copyWith(fontSize: 17, letterSpacing: -0.43, fontWeight: FontWeight.w600, color: palette.onPrimary),
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// `.buttonStyle(.borderedProminent)`, `.controlSize(.large)`, a 12 pt rounded rectangle: 52 pt tall, full width,
/// dimmed while pressed.
class _ProminentButton extends StatefulWidget {
  const _ProminentButton({required this.color, required this.onPressed, required this.child});

  final Color color;
  final VoidCallback? onPressed;
  final Widget child;

  @override
  State<_ProminentButton> createState() => _ProminentButtonState();
}

class _ProminentButtonState extends State<_ProminentButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: widget.onPressed != null,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onPressed == null ? null : (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) => setState(() => _pressed = false),
      onTap: widget.onPressed,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 120),
        opacity: widget.onPressed == null ? 0.5 : (_pressed ? 0.7 : 1),
        child: Container(
          height: 52,
          width: double.infinity,
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            color: widget.color,
            shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(12)),
          ),
          child: widget.child,
        ),
      ),
    ),
  );
}

/// SF `externaldrive.fill.badge.timemachine`: a drive with a clock-and-arrow badge at its lower left.
class BackupDriveGlyph extends StatelessWidget {
  const BackupDriveGlyph({super.key, required this.color, required this.size});

  final Color color;
  final Size size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(size: size, painter: _DrivePainter(color, settingsCardColor(context))),
  );
}

class _DrivePainter extends CustomPainter {
  const _DrivePainter(this.color, this.cutout);

  final Color color;
  final Color cutout;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final fill = Paint()..color = color;
    // The drive: a slanted top over a rounded box.
    final body = Path()
      ..moveTo(w * 0.36, h * 0.08)
      ..quadraticBezierTo(w * 0.38, 0, w * 0.45, 0)
      ..lineTo(w * 0.83, 0)
      ..quadraticBezierTo(w * 0.9, 0, w * 0.92, h * 0.08)
      ..lineTo(w * 0.99, h * 0.42)
      ..lineTo(w * 0.29, h * 0.42)
      ..close();
    canvas.drawPath(body, fill);
    canvas.drawRRect(RRect.fromLTRBR(w * 0.27, h * 0.47, w, h * 0.93, Radius.circular(h * 0.14)), fill);
    canvas.drawCircle(Offset(w * 0.88, h * 0.7), h * 0.065, Paint()..color = cutout);
    // The Time Machine badge: a clock in a ring, cut out of the drive.
    final c = Offset(w * 0.19, h * 0.7);
    final r = h * 0.3;
    canvas.drawCircle(c, r + h * 0.09, Paint()..color = cutout);
    final ring = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = h * 0.085
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(Rect.fromCircle(center: c, radius: r), -2.6, 5.0, false, ring);
    final hand = Paint()
      ..color = color
      ..strokeWidth = h * 0.075
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(c, c.translate(0, -r * 0.55), hand);
    canvas.drawLine(c, c.translate(r * 0.4, r * 0.25), hand);
    // The arrow head at the open end of the ring.
    final tip = c.translate(-r * 0.86, -r * 0.52);
    canvas.drawPath(
      Path()
        ..moveTo(tip.dx - h * 0.13, tip.dy - h * 0.02)
        ..lineTo(tip.dx + h * 0.1, tip.dy - h * 0.06)
        ..lineTo(tip.dx - h * 0.02, tip.dy + h * 0.15)
        ..close(),
      fill,
    );
  }

  @override
  bool shouldRepaint(_DrivePainter oldDelegate) => oldDelegate.color != color || oldDelegate.cutout != cutout;
}

/// What a restore did, and which sources still need their extensions, as J2K's restore summary.
class RestoreSummary extends ConsumerWidget {
  const RestoreSummary({super.key, required this.outcome});

  final BackupRestoreOutcome outcome;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final result = outcome.result;
    final installed = {for (final s in ref.watch(sourcesProvider)) s.id};
    final missing = [for (final e in result.sources.entries) if (!installed.contains(e.key)) e]
      ..sort((a, b) => a.value.compareTo(b.value));
    final l10n = context.l10n;
    return Column(
      children: [
        SettingsGroup(
          header: l10n.backupRestoredHeader,
          hasLeading: false,
          children: [
            SettingsValueRow(title: l10n.backupRestoredManga, value: '${result.mangaRestored}'),
            SettingsValueRow(title: l10n.backupRestoredNewChapters, value: '${result.chaptersAdded}'),
            SettingsValueRow(title: l10n.backupRestoredNewCategories, value: '${result.categoriesCreated}'),
            if (result.novelsRestored > 0 || result.novelChaptersAdded > 0) ...[
              SettingsValueRow(title: l10n.backupRestoredBooks, value: '${result.novelsRestored}'),
              SettingsValueRow(title: l10n.backupRestoredNewNovelChapters, value: '${result.novelChaptersAdded}'),
            ],
          ],
        ),
        if (missing.isNotEmpty)
          SettingsGroup(
            header: l10n.backupMissingSourcesHeader,
            hasLeading: false,
            footer: l10n.backupMissingSourcesFooter,
            children: [
              for (final e in missing) SettingsRow(title: e.value.isEmpty ? l10n.backupSourceFallback('${e.key}') : e.value, chevron: false),
            ],
          ),
        if (result.errors.isNotEmpty)
          SettingsGroup(
            header: l10n.backupErrorsHeader,
            hasLeading: false,
            children: [for (final e in result.errors) SettingsRow(title: e, chevron: false)],
          ),
      ],
    );
  }
}
