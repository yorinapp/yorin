/// The full-screen "Welcome to the new Yorin" page shown once after the one-time import from the native app
/// (Android: the Mihon-based app; iOS: the SwiftUI app updated in place). What came over, what needs the user, where
/// to report something missing, and one button into the app.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/router.dart';
import '../../app/services/launch_intro.dart';
import '../../data/importer/import_models.dart';
import '../../data/importer/migration_issue.dart';
import '../../design/theme.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/primary_button.dart';
import '../../l10n/l10n.dart';
import 'finish_update.dart';
import 'whats_new/whats_new_state.dart' show whatsNewProvider;
import '../settings/about_screen.dart' show AppLinks, linkOpenerProvider;
import '../settings/widgets/settings_icon.dart';
import '../settings/widgets/settings_page.dart' show pushSettingsPage;

/// What the welcome page shows. Zero counts have no row.
class WelcomeSummary {
  const WelcomeSummary({
    this.ios = false,
    this.manga = 0,
    this.media = 0,
    this.novels = 0,
    this.categories = 0,
    this.trackerLinks = 0,
    this.extensions = 0,
    this.downloads = 0,
    this.settings = 0,
    this.issues = const [],
    this.backupMade = false,
  });

  /// From the Android import's outcome.
  factory WelcomeSummary.fromAndroid(ImportOutcome outcome) => WelcomeSummary(
    manga: outcome.counts.libraryManga,
    media: outcome.counts.libraryMedia,
    novels: outcome.counts.libraryNovels,
    categories: outcome.counts.categories,
    trackerLinks: outcome.counts.tracks,
    settings: outcome.counts.settings,
    issues: outcome.issues,
    backupMade: outcome.report != null,
  );

  /// The iOS side: the numbers are counted in the library as it is now.
  final bool ios;
  final int manga, media, novels, categories, trackerLinks, extensions, downloads, settings;

  /// What did not come over, by name, with how to fix it.
  final List<MigrationIssue> issues;

  /// Whether the native files were copied to a backup folder first.
  final bool backupMade;

  bool get needsAttention => issues.isNotEmpty;
}

/// The summary to show at this launch (null when none). Bootstrap sets it on iOS; the Android notice shows its own.
final welcomeSummaryProvider = NotifierProvider<WelcomeSummaryNotifier, WelcomeSummary?>(WelcomeSummaryNotifier.new);

class WelcomeSummaryNotifier extends Notifier<WelcomeSummary?> {
  WelcomeSummaryNotifier([this._initial]);
  final WelcomeSummary? _initial;

  @override
  WelcomeSummary? build() => _initial;

  void dismiss() => state = null;
}

/// The launch step: shows the pending summary once.
Future<void> showPendingWelcome(ProviderContainer ref) async {
  final summary = ref.read(welcomeSummaryProvider);
  if (summary == null) return;
  ref.read(welcomeSummaryProvider.notifier).dismiss();
  ref.read(whatsNewProvider.notifier).updatedFromNative();
  final context = await rootContext();
  if (context == null || !context.mounted) return;
  await showWelcomeNewYorin(context, summary);
}

/// The root navigator's context once it exists: a slow first start runs the launch steps before the router has built
/// it, and the page would then never show. Null when it does not come within [timeout].
Future<BuildContext?> rootContext({Duration timeout = const Duration(seconds: 30)}) async {
  final waited = Stopwatch()..start();
  while (rootNavigatorKey.currentContext == null) {
    if (waited.elapsed > timeout) return null;
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  return rootNavigatorKey.currentContext;
}

/// Pushes the page over the app and completes when the user taps "Start reading".
Future<void> showWelcomeNewYorin(BuildContext context, WelcomeSummary summary) =>
    Navigator.of(context, rootNavigator: true).push<void>(
      CupertinoPageRoute<void>(fullscreenDialog: true, builder: (_) => WelcomeNewYorinPage(summary: summary)),
    );

class WelcomeNewYorinPage extends ConsumerStatefulWidget {
  const WelcomeNewYorinPage({super.key, required this.summary, this.onContinue});

  final WelcomeSummary summary;

  /// Replaces closing the page (tests).
  final VoidCallback? onContinue;

  @override
  ConsumerState<WelcomeNewYorinPage> createState() => _WelcomeNewYorinPageState();
}

class _WelcomeNewYorinPageState extends ConsumerState<WelcomeNewYorinPage> with SingleTickerProviderStateMixin {
  late final AnimationController _entrance = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _entrance.value = 1;
    } else {
      _entrance.forward();
    }
  }

  @override
  void dispose() {
    _entrance.dispose();
    super.dispose();
  }

  /// A block that fades and rises in, [index] steps after the first.
  Widget _step(int index, Widget child) {
    final start = (index * 0.12).clamp(0.0, 0.7);
    final curve = CurvedAnimation(parent: _entrance, curve: Interval(start, (start + 0.35).clamp(0.0, 1.0), curve: Curves.easeOutCubic));
    return FadeTransition(
      opacity: curve,
      child: SlideTransition(
        position: Tween(begin: const Offset(0, 0.05), end: Offset.zero).animate(curve),
        child: child,
      ),
    );
  }

  void _continue() {
    final custom = widget.onContinue;
    if (custom != null) {
      custom();
    } else {
      Navigator.of(context).pop();
    }
  }

  /// Closes the page and opens "Finish the update" over the app.
  void _fixNow() {
    final navigator = Navigator.of(context);
    final title = context.l10n.coreFinishTitle;
    _continue();
    pushSettingsPage(navigator.context, title, const FinishUpdateScreen());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final palette = context.palette;
    final dark = YorinTheme.isDark(context);
    final summary = widget.summary;
    final secondary = CupertinoColors.secondaryLabel.resolveFrom(context);
    final card = palette.card(dark: dark);
    final rows = <_Row>[
      if (summary.manga > 0) _Row(l10n.coreImportCountManga(summary.manga), CupertinoIcons.book_fill, const Color(0xFFFF9500), 'books.vertical.fill'),
      if (summary.media > 0) _Row(l10n.coreImportCountMedia(summary.media), CupertinoIcons.tv_fill, const Color(0xFFAF52DE), 'tv.fill'),
      if (summary.novels > 0) _Row(l10n.coreImportCountNovels(summary.novels), CupertinoIcons.doc_text_fill, const Color(0xFF34C759), 'text.book.closed.fill'),
      if (summary.categories > 0) _Row(l10n.coreImportCountCategories(summary.categories), CupertinoIcons.folder_fill, const Color(0xFF007AFF), 'folder.fill'),
      if (summary.trackerLinks > 0) _Row(l10n.coreImportCountTrackerLinks(summary.trackerLinks), CupertinoIcons.link, const Color(0xFF5AC8FA), 'link'),
      if (summary.extensions > 0) _Row(l10n.coreWelcomeCountExtensions(summary.extensions), CupertinoIcons.square_grid_2x2_fill, const Color(0xFFFF2D55), 'puzzlepiece.extension.fill'),
      if (summary.downloads > 0) _Row(l10n.coreWelcomeCountDownloads(summary.downloads), CupertinoIcons.arrow_down_circle_fill, const Color(0xFF30B0C7), 'arrow.down.circle.fill'),
      if (summary.settings > 0) _Row(l10n.coreWelcomeCountSettings(summary.settings), CupertinoIcons.gear_solid, const Color(0xFF8E8E93), 'gearshape.fill'),
    ];
    return PopScope(
      canPop: false,
      child: CupertinoPageScaffold(
        backgroundColor: palette.background,
        child: Stack(
          children: [
            const Positioned.fill(child: _Glow()),
            SafeArea(
              child: Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(24, 32, 24, 16),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 520),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _step(
                                0,
                                Center(
                                  child: ExcludeSemantics(
                                    child: CustomPaint(
                                      size: const Size.square(132),
                                      painter: IntroPainter(frame: const IntroFrame(), light: !dark),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 20),
                              _step(
                                1,
                                Semantics(
                                  header: true,
                                  child: Text(
                                    l10n.coreImportWelcomeTitle,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800, letterSpacing: 0.4, height: 1.1, color: palette.onSurface),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                              _step(
                                2,
                                Text(
                                  summary.ios ? l10n.coreWelcomeSubtitleIos : l10n.coreWelcomeSubtitleAndroid,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 17, letterSpacing: -0.43, color: secondary),
                                ),
                              ),
                              if (rows.isNotEmpty) ...[
                                const SizedBox(height: 32),
                                _step(3, _Heading(summary.needsAttention ? l10n.coreWelcomeCameWithYouPartly : l10n.coreWelcomeCameWithYou)),
                                const SizedBox(height: 8),
                                _step(
                                  3,
                                  _Card(color: card, children: [for (final row in rows) _CountRow(row: row)]),
                                ),
                              ],
                              if (summary.needsAttention) ...[
                                const SizedBox(height: 24),
                                _step(4, _Heading(l10n.coreWelcomeAttention)),
                                const SizedBox(height: 8),
                                _step(
                                  4,
                                  _Card(
                                    color: card,
                                    children: [
                                      for (final issue in summary.issues)
                                        Padding(
                                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                          child: Row(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              const Padding(
                                                padding: EdgeInsets.only(top: 2),
                                                child: Icon(CupertinoIcons.exclamationmark_triangle_fill, size: 17, color: Color(0xFFFF9500)),
                                              ),
                                              const SizedBox(width: 12),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Text(issue.message, style: TextStyle(fontSize: 15, color: palette.onSurface)),
                                                    if (issue.items.isNotEmpty) ...[
                                                      const SizedBox(height: 4),
                                                      Text(issue.items.join('\n'), style: TextStyle(fontSize: 13, color: secondary)),
                                                    ],
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                              const SizedBox(height: 24),
                              _step(
                                5,
                                _Card(
                                  color: card,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.all(16),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Semantics(
                                            header: true,
                                            child: Text(
                                              l10n.coreWelcomeMissingTitle,
                                              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: palette.onSurface),
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(l10n.coreWelcomeMissingBody, style: TextStyle(fontSize: 15, color: secondary)),
                                          const SizedBox(height: 4),
                                          CupertinoButton(
                                            padding: EdgeInsets.zero,
                                            minimumSize: const Size(44, 44),
                                            alignment: Alignment.centerLeft,
                                            onPressed: () => ref.read(linkOpenerProvider)(AppLinks.discord),
                                            child: Text(l10n.coreWelcomeReport, style: TextStyle(fontSize: 17, color: palette.readableAccent(card))),
                                          ),
                                          Text(
                                            summary.backupMade ? l10n.coreWelcomeKeptWithBackup : l10n.coreWelcomeKept,
                                            style: TextStyle(fontSize: 13, color: secondary),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: _step(
                        6,
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            PressableScale(
                          onPressed: _continue,
                          child: Semantics(
                            button: true,
                            child: Container(
                              height: 50,
                              width: double.infinity,
                              alignment: Alignment.center,
                              decoration: ShapeDecoration(
                                color: palette.primary,
                                shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14)),
                              ),
                              child: Text(
                                l10n.coreStartReading,
                                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: palette.onPrimary),
                              ),
                            ),
                          ),
                            ),
                            if (summary.needsAttention) ...[
                              const SizedBox(height: 4),
                              CupertinoButton(
                                minimumSize: const Size(44, 44),
                                padding: const EdgeInsets.symmetric(horizontal: 16),
                                onPressed: _fixNow,
                                child: Text(
                                  l10n.coreFinishNow,
                                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: palette.readableAccent(palette.background)),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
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
}

class _Row {
  const _Row(this.title, this.icon, this.color, this.symbol);
  final String title;
  final IconData icon;
  final Color color;
  final String symbol;
}

class _CountRow extends StatelessWidget {
  const _CountRow({required this.row});
  final _Row row;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    child: Row(
      children: [
        SettingsIcon(icon: row.icon, color: row.color, size: 32, symbol: row.symbol),
        const SizedBox(width: 14),
        Expanded(
          child: Text(
            row.title,
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w500, color: context.palette.onSurface),
          ),
        ),
        const Icon(CupertinoIcons.checkmark_alt_circle_fill, size: 20, color: Color(0xFF34C759)),
      ],
    ),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        text,
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: context.palette.onSurface),
      ),
    ),
  );
}

class _Card extends StatelessWidget {
  const _Card({required this.color, required this.children});
  final Color color;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(
      color: color,
      shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(16)),
    ),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
  );
}

/// A soft glow of the accent colour at the top, as the onboarding's.
class _Glow extends StatelessWidget {
  const _Glow();

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ExcludeSemantics(
      child: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          height: 460,
          width: double.infinity,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment.topCenter,
                radius: 1.0,
                colors: [palette.primary.withValues(alpha: 0.24), palette.primary.withValues(alpha: 0)],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
