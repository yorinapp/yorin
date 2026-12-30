/// Import from Stremio (port of `StremioImportViews.swift`): the Settings section, and the sheet with the link code,
/// the preview with what comes over, the progress, the result and the failure.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/theme.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/palette_extras.dart';
import '../../account/account_platform.dart' show qrCodeBuilderProvider;
import '../../settings/widgets/settings_group.dart';
import '../../settings/widgets/settings_icon.dart';
import '../../sources/sheet_frame.dart';
import '../../tracking/tracker_import/tracker_import_screen.dart' show TrackerImportRow;
import '../import/stremio_account.dart';
import '../import/stremio_importer.dart';
import 'stremio_nav.dart';
import '../../../design/widgets/bottom_inset.dart';
import '../../../l10n/l10n.dart';

/// The sheet's tint (iOS `palette.primary`): the theme accent, as Manga's screens take it.
Color _accent(BuildContext context) => context.palette.primary;

/// The copy the Import section and the sheet show (iOS `StremioImportViews`), kept pure for tests.
abstract final class StremioImportText {
  static String get connectedFooter => currentL10n().browseStremioConnectedFooter;
  static String get signedOutFooter => currentL10n().browseStremioSignedOutFooter;
  static String get disconnectMessage => currentL10n().browseStremioDisconnectMessage;

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  /// "10:42 AM".
  static String time(DateTime d) {
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    return '$h:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
  }

  /// iOS `accountLine`: "me@mail.com · last import today, 10:42 AM" ("Dec 3" on another day); "Signed in" with
  /// neither.
  static String accountLine({String? email, DateTime? lastImportAt, DateTime? now}) {
    final parts = <String>[if (email != null && email.isNotEmpty) email];
    if (lastImportAt != null) {
      final today = now ?? DateTime.now();
      final sameDay =
          lastImportAt.year == today.year && lastImportAt.month == today.month && lastImportAt.day == today.day;
      final day = sameDay ? currentL10n().browseToday : '${_months[lastImportAt.month - 1]} ${lastImportAt.day}';
      parts.add(currentL10n().browseLastImport(day, time(lastImportAt)));
    }
    return parts.isEmpty ? currentL10n().browseSignedIn : parts.join(' · ');
  }
}

/// Settings › Library › Import (iOS `ImportSettingsSection`): "Import from trackers", then "Import from Stremio" with
/// a NEW badge; once signed in, the Stremio row with the email and the last import, Import again (or the running
/// import) and Disconnect. The footer follows the state. The sheet opens by itself while an import runs.
class StremioImportSettingsSection extends ConsumerWidget {
  const StremioImportSettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(stremioAccountProvider);
    final importer = ref.watch(stremioImporterProvider);
    final notifier = ref.read(stremioImporterProvider.notifier);
    ref.listen(stremioImporterProvider.select((s) => s.showsSheet), (was, now) {
      if (now && was != true) showStremioImportSheet(context);
    });
    final accent = _accent(context);
    return SettingsGroup(
      header: context.l10n.browseImport,
      footer: account.isConnected ? StremioImportText.connectedFooter : StremioImportText.signedOutFooter,
      children: [
        const TrackerImportRow(),
        if (!account.isConnected)
          _ImportFromStremioRow(
            onTap: () => importer.isRunning && !importer.showsSheet ? notifier.showSheet() : notifier.begin(),
          )
        else ...[
          SettingsRow(
            title: 'Stremio',
            subtitle: StremioImportText.accountLine(email: account.email, lastImportAt: account.lastImportAt),
            icon: CupertinoIcons.link,
            symbol: 'link',
            color: CupertinoColors.systemIndigo,
          ),
          if (importer.isImporting)
            _ImportingRow(current: importer.current, onTap: notifier.showSheet)
          else
            _ButtonRow(
              title: context.l10n.browseImportAgain,
              color: accent,
              identifier: 'stremio-import-again',
              onTap: notifier.begin,
            ),
          _ButtonRow(
            title: context.l10n.browseDisconnect,
            color: CupertinoColors.systemRed.resolveFrom(context),
            identifier: 'stremio-disconnect',
            onTap: () => confirmStremioDisconnect(context, ref),
          ),
        ],
      ],
    );
  }
}

/// "Importing… <title>" with a spinner (iOS: a `ProgressView` and the secondary text in a Button).
class _ImportingRow extends StatelessWidget implements SettingsRowLeading {
  const _ImportingRow({required this.current, required this.onTap});
  final String current;
  final VoidCallback? onTap;

  @override
  bool get hasIcon => false;

  @override
  Widget build(BuildContext context) => SettingsRowBody(
        minHeight: SettingsMetrics.rowHeight,
        onTap: onTap,
        child: Row(children: [
          const CupertinoActivityIndicator(),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              context.l10n.browseImportingTitle(current),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: CupertinoTheme.of(context).textTheme.textStyle.copyWith(
                    fontSize: SettingsMetrics.titleSize,
                    letterSpacing: -0.43,
                    color: settingsSecondaryLabel(context),
                  ),
            ),
          ),
        ]),
      );
}

/// A plain `Button(title)` row in a Form, in [color].
class _ButtonRow extends StatelessWidget implements SettingsRowLeading {
  const _ButtonRow({required this.title, required this.color, required this.onTap, this.identifier});
  final String title;
  final Color color;
  final VoidCallback onTap;
  final String? identifier;

  @override
  bool get hasIcon => false;

  @override
  Widget build(BuildContext context) =>
      SettingsRow(title: title, titleColor: color, onTap: onTap, chevron: false, identifier: identifier);
}

/// "Import from Stremio" with "Library, watch progress and add-ons", the indigo link icon, a NEW badge after the text
/// and the chevron.
class _ImportFromStremioRow extends StatelessWidget implements SettingsRowLeading {
  const _ImportFromStremioRow({required this.onTap});
  final VoidCallback onTap;

  @override
  bool get hasIcon => true;

  @override
  Widget build(BuildContext context) {
    final base = CupertinoTheme.of(context).textTheme.textStyle;
    final accent = _accent(context);
    return SettingsRowBody(
      onTap: onTap,
      identifier: 'stremio-import',
      minHeight: SettingsMetrics.subtitleRowHeight,
      child: Row(children: [
        const SettingsIcon(icon: CupertinoIcons.link, symbol: 'link', color: CupertinoColors.systemIndigo),
        const SizedBox(width: SettingsMetrics.iconGap),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                context.l10n.browseImportFromStremio,
                style: base.copyWith(
                  color: context.palette.onSurface,
                  fontSize: SettingsMetrics.titleSize,
                  height: 22 / 17,
                  letterSpacing: -0.43,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                context.l10n.browseImportFromStremioSubtitle,
                style: base.copyWith(
                  color: settingsSecondaryLabel(context),
                  fontSize: SettingsMetrics.subtitleSize,
                  height: 16 / 12,
                  letterSpacing: 0,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        ExcludeSemantics(
          child: DecoratedBox(
            decoration: ShapeDecoration(color: accent.withValues(alpha: 0.16), shape: const StadiumBorder()),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Text(context.l10n.browseBadgeNew, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: accent)),
            ),
          ),
        ),
        const Spacer(),
        const SettingsChevron(),
      ]),
    );
  }
}

/// iOS `confirmationDialog("Disconnect Stremio?")`: the action sheet with the message and a destructive Disconnect.
Future<void> confirmStremioDisconnect(BuildContext context, WidgetRef ref) async {
  final ok = await showCupertinoModalPopup<bool>(
    context: context,
    builder: (sheet) => CupertinoActionSheet(
      title: Text(context.l10n.browseDisconnectStremio),
      message: Text(StremioImportText.disconnectMessage),
      actions: [
        CupertinoActionSheetAction(
          isDestructiveAction: true,
          onPressed: () => Navigator.of(sheet).pop(true),
          child: Text(sheet.l10n.browseDisconnect),
        ),
      ],
      cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.of(sheet).pop(false), child: Text(sheet.l10n.commonCancel)),
    ),
  );
  if (ok == true) await ref.read(stremioImporterProvider.notifier).disconnect();
}

/// Opens the import sheet: "Import from Stremio", Cancel on the left until the result shows.
Future<void> showStremioImportSheet(BuildContext context) => showSourcesSheet<void>(
  context,
  title: context.l10n.browseImportFromStremio,
  heightFactor: 0.88,
  doneLabel: '',
  leading: const _CancelButton(),
  builder: (_) => const StremioImportSheet(),
).then((_) {
  if (context.mounted) ProviderScope.containerOf(context).read(stremioImporterProvider.notifier).dismiss();
});

class _CancelButton extends ConsumerWidget {
  const _CancelButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finished = ref.watch(stremioImporterProvider.select((s) => s.phase is ImportFinished));
    if (finished) return const SizedBox.shrink();
    return CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size(44, 44),
      onPressed: () => Navigator.of(context).pop(),
      child: Text(context.l10n.commonCancel, style: IosType.body.copyWith(color: _accent(context))),
    );
  }
}

class StremioImportSheet extends ConsumerWidget {
  const StremioImportSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(stremioImporterProvider);
    final notifier = ref.read(stremioImporterProvider.notifier);
    final palette = context.palette;
    final phase = state.phase;
    Widget centered(Widget child) => LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: Center(child: Padding(padding: const EdgeInsets.all(24), child: child)),
            ),
          ),
        );
    return switch (phase) {
      ImportIdle() => const SizedBox.shrink(),
      ImportLinking(:final link) => StremioLinkView(code: link.code, link: link.link),
      ImportLoading() => centered(Column(mainAxisSize: MainAxisSize.min, children: [
          const CupertinoActivityIndicator(),
          const SizedBox(height: 14),
          Text(context.l10n.browseReadingStremioLibrary, style: IosType.body.copyWith(color: palette.secondaryText)),
        ])),
      ImportPreviewPhase() => _Preview(state: state),
      ImportRunning(:final done, :final total) => centered(_Running(done: done, total: total, current: state.current)),
      ImportFinished() => _Result(state: state),
      ImportFailed(:final message, :final signInAgain) => centered(Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(CupertinoIcons.exclamationmark_triangle_fill, size: 34, color: Color(0xFFFF9500)),
          const SizedBox(height: 14),
          Text(message, textAlign: TextAlign.center, style: IosType.body.copyWith(color: palette.onSurface)),
          const SizedBox(height: 14),
          StremioPrimaryButton(label: signInAgain ? context.l10n.browseSignInAgain : context.l10n.browseTryAgain, onTap: notifier.retry),
        ])),
    };
  }
}

/// The big accent button (iOS `StremioPrimaryButtonStyle`): the amber accent with dark text on dark themes, the
/// darker amber with white text on light; headline, 50 tall, 14-point corners.
class StremioPrimaryButton extends StatefulWidget {
  const StremioPrimaryButton({super.key, required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  State<StremioPrimaryButton> createState() => _StremioPrimaryButtonState();
}

class _StremioPrimaryButtonState extends State<StremioPrimaryButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: Opacity(
          opacity: _pressed ? 0.8 : 1,
          child: Container(
            constraints: const BoxConstraints(minHeight: 50),
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              color: context.palette.primary,
              shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14)),
            ),
            child: Text(
              widget.label,
              style: IosType.headline.copyWith(color: context.palette.onPrimary),
            ),
          ),
        ),
      ),
    );
  }
}

/// Rows in one themed card (iOS `StremioCard`), with hairlines between them.
class _Card extends StatelessWidget {
  const _Card({required this.children, this.padding = EdgeInsets.zero, this.radius = 16});
  final List<Widget> children;
  final EdgeInsets padding;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final divider = Container(height: 0.5, color: palette.onSurface.withValues(alpha: 0.15));
    return Container(
      padding: padding,
      decoration: ShapeDecoration(
        color: palette.card(dark: context.isDark),
        shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(radius)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (i, child) in children.indexed) ...[if (i > 0) divider, child],
      ]),
    );
  }
}

/// iOS `CardHeader`: a section title above a card.
class _CardHeader extends StatelessWidget {
  const _CardHeader(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Semantics(
        header: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(title.toUpperCase(), style: IosType.footnote.semibold.copyWith(color: context.palette.secondaryText)),
        ),
      );
}

/// The link code (iOS `StremioLinkView`): the link icon, "Sign in on stremio.com", the code in tiles, a QR code of the
/// link, "Open stremio.com", the waiting line, and where the password stays.
class StremioLinkView extends ConsumerWidget {
  const StremioLinkView({super.key, required this.code, required this.link});
  final String code;
  final String link;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final accent = _accent(context);
    final characters = code.split('');
    return ListView(
      padding: const EdgeInsets.all(16).plusBottomInset(context),
      children: [
        Center(
          child: ExcludeSemantics(
            child: Container(
              width: 54,
              height: 54,
              decoration: ShapeDecoration(
                color: accent.withValues(alpha: 0.14),
                shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: Icon(CupertinoIcons.link, size: 24, weight: 600, color: accent),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          context.l10n.browseSignInOnStremio,
          textAlign: TextAlign.center,
          style: IosType.title2.copyWith(fontWeight: FontWeight.w800, color: palette.onSurface),
        ),
        const SizedBox(height: 14),
        Text(
          context.l10n.browseStremioLinkInstructions,
          textAlign: TextAlign.center,
          style: IosType.subheadline.copyWith(color: palette.secondaryText),
        ),
        const SizedBox(height: 14),
        Semantics(
          label: context.l10n.browseCodeLabel(characters.join(' ')),
          excludeSemantics: true,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final (i, character) in characters.indexed) ...[
                if (i > 0) const SizedBox(width: 10),
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 60, minHeight: 68),
                    child: Container(
                      alignment: Alignment.center,
                      decoration: ShapeDecoration(
                        color: palette.card(dark: context.isDark),
                        shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      child: Text(
                        character,
                        style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800, color: palette.onSurface),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        Center(child: ref.watch(qrCodeBuilderProvider)(context, link, 150)),
        const SizedBox(height: 8),
        Text(
          context.l10n.browseScanWithAnother,
          textAlign: TextAlign.center,
          style: IosType.caption.copyWith(color: palette.secondaryText),
        ),
        const SizedBox(height: 14),
        Semantics(
          identifier: 'stremio-open',
          child: StremioPrimaryButton(label: context.l10n.browseOpenStremio, onTap: () => ref.read(stremioOpenUrlProvider)(link)),
        ),
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const CupertinoActivityIndicator(),
            const SizedBox(width: 8),
            Text(context.l10n.browseWaitingForStremio, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          context.l10n.browseCodeWorks10Min,
          textAlign: TextAlign.center,
          style: IosType.caption.copyWith(color: palette.secondaryText),
        ),
        const SizedBox(height: 38),
        Text(
          context.l10n.browsePasswordStays,
          textAlign: TextAlign.center,
          style: IosType.footnote.copyWith(color: palette.secondaryText),
        ),
      ],
    );
  }
}

/// iOS `StremioPreviewView`.
class _Preview extends ConsumerWidget {
  const _Preview({required this.state});
  final StremioImporterState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(stremioImporterProvider.notifier);
    final preview = state.preview;
    final palette = context.palette;
    Widget tile(int value, String title) => Expanded(
          child: MergeSemantics(
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: ShapeDecoration(
                color: palette.card(dark: context.isDark),
                shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _number(value),
                    maxLines: 1,
                    style: const TextStyle(fontSize: 28).copyWith(
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: palette.onSurface,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(title, style: IosType.caption.copyWith(color: palette.secondaryText)),
              ]),
            ),
          ),
        );
    Widget stat(String title, int value) => ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              Expanded(child: Text(title, style: IosType.body.copyWith(color: palette.onSurface))),
              Text(
                _number(value),
                style: IosType.body.copyWith(color: palette.secondaryText, fontFeatures: const [FontFeature.tabularFigures()]),
              ),
            ]),
          ),
        );
    Widget choice(String title, String subtitle, IconData icon, String symbol, Color color, bool value, ValueChanged<bool> onChanged) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: SettingsSwitchRow(
            title: title,
            subtitle: subtitle,
            icon: icon,
            symbol: symbol,
            color: color,
            value: value,
            onChanged: onChanged,
          ),
        );
    Widget note(String text) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(text, style: IosType.footnote.copyWith(color: palette.secondaryText)),
        );
    const gap = SizedBox(height: 14);
    return ListView(
      padding: const EdgeInsets.all(16).plusBottomInset(context),
      children: [
        Text(context.l10n.browseFoundInStremio, style: IosType.title2.copyWith(fontWeight: FontWeight.w800, color: palette.onSurface)),
        if (preview.email.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(context.l10n.browseSignedInAs(preview.email), style: IosType.subheadline.copyWith(color: palette.secondaryText)),
        ],
        gap,
        Row(children: [
          tile(preview.movies, context.l10n.browseMovies),
          const SizedBox(width: 10),
          tile(preview.shows, context.l10n.browseShows),
          const SizedBox(width: 10),
          tile(preview.anime, context.l10n.browseAnime),
        ]),
        gap,
        _Card(children: [
          stat(context.l10n.browseInProgress, preview.inProgress),
          stat(context.l10n.browseEpisodesWatched, preview.episodesWatched),
          stat(context.l10n.browseCantBePlaced, preview.cantPlace),
        ]),
        gap,
        note(context.l10n.browseUnknownIdsSkipped),
        gap,
        _CardHeader(context.l10n.browseImport),
        gap,
        _Card(children: [
          choice(context.l10n.browseLibrary, context.l10n.browseTitlesSavedInStremio(preview.libraryCount), CupertinoIcons.book_fill, 'books.vertical.fill',
              CupertinoColors.systemBlue, state.importLibrary, notifier.setImportLibrary),
          choice(context.l10n.browseWatchProgress, context.l10n.browseWatchProgressSubtitle, CupertinoIcons.clock_fill, 'clock.fill',
              CupertinoColors.systemIndigo, state.importProgress, notifier.setImportProgress),
          choice(context.l10n.browseAddonsCount(preview.addons), context.l10n.browseCinemetaSkipped, CupertinoIcons.cube_box_fill,
              'puzzlepiece.extension.fill', CupertinoColors.systemGrey, state.importAddons, notifier.setImportAddons),
        ]),
        gap,
        note(context.l10n.browseNothingRemoved),
        gap,
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Semantics(
            identifier: 'stremio-import-start',
            child: StremioPrimaryButton(label: context.l10n.browseImport, onTap: notifier.start),
          ),
        ),
      ],
    );
  }
}

/// "1,234" (iOS `Int.formatted()`).
String _number(int value) {
  final digits = value.abs().toString();
  final out = StringBuffer(value < 0 ? '-' : '');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
    out.write(digits[i]);
  }
  return out.toString();
}

/// iOS `importing(done:total:)`: the bar, "Importing X of N", the current title, that it keeps going, and Stop.
class _Running extends ConsumerWidget {
  const _Running({required this.done, required this.total, required this.current});
  final int done;
  final int total;
  final String current;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final accent = _accent(context);
    final fraction = total <= 0 ? 0.0 : (done / total).clamp(0.0, 1.0);
    final shown = done + 1 < total ? done + 1 : total;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: SizedBox(
            height: 4,
            child: Stack(children: [
              ColoredBox(color: palette.onSurface.withValues(alpha: 0.12), child: const SizedBox.expand()),
              FractionallySizedBox(widthFactor: fraction, child: ColoredBox(color: accent, child: const SizedBox.expand())),
            ]),
          ),
        ),
        const SizedBox(height: 18),
        Text(context.l10n.browseImportingOf(shown, total), style: IosType.headline.copyWith(color: palette.onSurface)),
        const SizedBox(height: 18),
        Text(current, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
        const SizedBox(height: 18),
        Text(context.l10n.browseKeepsGoing, style: IosType.footnote.copyWith(color: palette.secondaryText)),
        const SizedBox(height: 18),
        CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: const Size(44, 44),
          onPressed: () => ref.read(stremioImporterProvider.notifier).cancel(),
          child: Text(context.l10n.browseStop, style: IosType.body.copyWith(color: CupertinoColors.systemRed.resolveFrom(context))),
        ),
      ],
    );
  }
}

/// iOS `StremioResultView`.
class _Result extends ConsumerWidget {
  const _Result({required this.state});
  final StremioImporterState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final accent = _accent(context);
    final result = state.result;
    Widget line(String title, String? subtitle, int value) => ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: IosType.body.copyWith(color: palette.onSurface)),
                  if (subtitle != null) ...[
                    const SizedBox(height: 1),
                    Text(subtitle, style: IosType.caption.copyWith(color: palette.secondaryText)),
                  ],
                ]),
              ),
              Text(
                _number(value),
                style: IosType.body.copyWith(color: palette.secondaryText, fontFeatures: const [FontFeature.tabularFigures()]),
              ),
            ]),
          ),
        );
    void done() {
      ref.read(stremioImporterProvider.notifier).reset();
      Navigator.of(context).pop();
    }

    const gap = SizedBox(height: 14);
    final skipped = result?.skippedTitles ?? const <String>[];
    return ListView(
      padding: const EdgeInsets.all(16).plusBottomInset(context),
      children: [
        ExcludeSemantics(child: Icon(CupertinoIcons.checkmark, size: 30, weight: 700, color: accent)),
        gap,
        Text(
          context.l10n.browseImportedFromStremio,
          textAlign: TextAlign.center,
          style: IosType.title2.copyWith(fontWeight: FontWeight.w800, color: palette.onSurface),
        ),
        gap,
        Text(
          context.l10n.browseImportedSubtitle,
          textAlign: TextAlign.center,
          style: IosType.subheadline.copyWith(color: palette.secondaryText),
        ),
        gap,
        _Card(children: [
          line(context.l10n.browseAddedToLibrary, null, result?.added ?? 0),
          line(context.l10n.browseAlreadyInLibrary, context.l10n.browseAlreadyInLibrarySubtitle, result?.alreadyThere ?? 0),
          line(context.l10n.browseEpisodesMarkedWatched, null, result?.episodesWatched ?? 0),
          line(context.l10n.browseResumePoints, null, result?.resumePoints ?? 0),
          line(
            context.l10n.browseAddonsAdded,
            (result?.addonsSkipped ?? 0) > 0 ? context.l10n.browseAddonsSkippedCount(result!.addonsSkipped) : null,
            result?.addonsAdded ?? 0,
          ),
        ]),
        if (skipped.isNotEmpty) ...[
          gap,
          _CardHeader(context.l10n.browseSkippedHeader(skipped.length)),
          gap,
          _Card(
            padding: const EdgeInsets.all(14),
            radius: 14,
            children: [
              Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(context.l10n.browseTitlesCouldNotBePlaced(skipped.length), style: IosType.body.copyWith(color: palette.onSurface)),
                    const SizedBox(height: 2),
                    Text(context.l10n.browseIdsUnknown, style: IosType.caption.copyWith(color: palette.secondaryText)),
                  ]),
                ),
                GestureDetector(
                  onTap: () => _showSkipped(context, skipped),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: ShapeDecoration(color: accent.withValues(alpha: 0.16), shape: const StadiumBorder()),
                    child: Text(context.l10n.browseShowSkipped, style: IosType.footnote.bold.copyWith(color: accent)),
                  ),
                ),
              ]),
            ],
          ),
        ],
        gap,
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            context.l10n.browseImportAgainLater,
            style: IosType.footnote.copyWith(color: palette.secondaryText),
          ),
        ),
        gap,
        Semantics(identifier: 'stremio-import-done', child: StremioPrimaryButton(label: context.l10n.commonDone, onTap: done)),
      ],
    );
  }

  /// The skipped titles in a list sheet, "Skipped" with Done.
  static Future<void> _showSkipped(BuildContext context, List<String> titles) => showSourcesSheet<void>(
        context,
        title: context.l10n.browseSkipped,
        builder: (sheet) {
          final palette = sheet.palette;
          return ListView.separated(
            padding: const EdgeInsets.symmetric(vertical: 16).plusBottomInset(sheet),
            itemCount: titles.length,
            separatorBuilder: (_, _) => Padding(
              padding: const EdgeInsets.only(left: 16),
              child: Container(height: 0.5, color: palette.onSurface.withValues(alpha: 0.15)),
            ),
            itemBuilder: (_, i) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
              child: Text(titles[i], style: IosType.body.copyWith(color: palette.onSurface)),
            ),
          );
        },
      );
}
